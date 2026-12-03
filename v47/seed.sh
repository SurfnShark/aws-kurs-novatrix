#!/usr/bin/env bash
set -euo pipefail
umask 077

db_host=$1
alb_host=$2
read -r db_master
db_master=${db_master%$'\r'}
[[ $db_master =~ ^[a-f0-9]{40}$ ]]
[[ $alb_host =~ ^[a-zA-Z0-9.-]+$ ]]
mountpoint -q /var/www/html
db_password=$(</etc/novatrix-v45/database-password)
admin_config=$(mktemp)
trap 'rm -f "$admin_config"' EXIT
cat > "$admin_config" <<EOF
[client]
host=$db_host
user=novatrixadmin
password=$db_master
ssl-ca=/etc/novatrix-v45/rds-ca.pem
ssl-verify-server-cert
EOF
unset db_master
mariadb --defaults-extra-file="$admin_config" <<SQL
CREATE USER IF NOT EXISTS 'wordpress'@'10.0.3.%' IDENTIFIED BY '$db_password' REQUIRE SSL;
ALTER USER 'wordpress'@'10.0.3.%' IDENTIFIED BY '$db_password' REQUIRE SSL;
GRANT ALL PRIVILEGES ON wordpress.* TO 'wordpress'@'10.0.3.%';
SQL
rm -f "$admin_config"
unset db_password
cd /var/www/html
/usr/local/bin/wp --allow-root option update siteurl "http://$alb_host"
/usr/local/bin/wp --allow-root option update home "http://$alb_host"
cat > healthz.php <<'PHP'
<?php
define('SHORTINIT', true);
require __DIR__ . '/wp-load.php';

if ((int) $wpdb->get_var('SELECT 1') !== 1) {
    http_response_code(503);
    exit("unavailable\n");
}

header('Content-Type: text/plain');
header('Cache-Control: no-store');
header('X-Novatrix-Node: ' . substr(hash('sha256', gethostname()), 0, 12));
echo "ok\n";
PHP
chmod 644 healthz.php
