#!/usr/bin/env bash
set -euo pipefail
umask 077

db_host=$1
file_system=$2
site_url=$3
read -r db_master
db_master=${db_master%$'\r'}
[[ $db_master =~ ^[a-f0-9]{40}$ ]]
[[ $site_url == https://novatrix.lab ]]

dnf install -y httpd mod_ssl php8.3 php8.3-fpm php8.3-mysqlnd \
  php8.3-gd php8.3-mbstring php8.3-xml php8.3-zip mariadb105 amazon-efs-utils
install -d -m 755 /var/www/html /etc/novatrix-v45
if [[ ! -s /etc/novatrix-v45/rds-ca.pem ]]; then
  curl -fsSLo /etc/novatrix-v45/rds-ca.pem \
    https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
fi
chmod 644 /etc/novatrix-v45/rds-ca.pem
cat /etc/pki/tls/certs/ca-bundle.crt /etc/novatrix-v45/rds-ca.pem \
  > /etc/novatrix-v45/php-ca.pem
chmod 644 /etc/novatrix-v45/php-ca.pem
printf '%s\n' 'openssl.cafile=/etc/novatrix-v45/php-ca.pem' \
  > /etc/php.d/99-novatrix-ca.ini

if ! awk '$2 == "/var/www/html" && $3 == "efs" {found=1} END {exit !found}' /etc/fstab; then
  printf '%s:/ /var/www/html efs _netdev,tls,iam,noresvport 0 0\n' "$file_system" >> /etc/fstab
fi
if ! mountpoint -q /var/www/html; then
  mount /var/www/html
fi
systemctl daemon-reload

if ! openssl x509 -in /etc/pki/tls/certs/localhost.crt -noout -checkend 86400 \
    -checkhost novatrix.lab 2>/dev/null | grep -q 'does match certificate'; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 90 -subj '/CN=novatrix.lab' \
    -addext 'subjectAltName=DNS:novatrix.lab' \
    -keyout /etc/pki/tls/private/localhost.key \
    -out /etc/pki/tls/certs/localhost.crt
fi
chmod 644 /etc/pki/tls/certs/localhost.crt
cat > /etc/httpd/conf.d/novatrix.conf <<'APACHE'
<VirtualHost *:80>
    Redirect permanent / https://novatrix.lab/
</VirtualHost>
<Directory /var/www/html>
    Options -Indexes
    AllowOverride None
</Directory>
<Files "wp-config.php">
    Require all denied
</Files>
APACHE
mkdir -p /etc/systemd/system/httpd.service.d
printf '%s\n' '[Unit]' 'RequiresMountsFor=/var/www/html' \
  > /etc/systemd/system/httpd.service.d/efs.conf
systemctl daemon-reload

if [[ ! -x /usr/local/bin/wp ]]; then
  curl -fsSLo /usr/local/bin/wp \
    https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod 755 /usr/local/bin/wp
fi
cd /var/www/html
wp_root() { /usr/local/bin/wp --allow-root "$@"; }
if [[ ! -f wp-includes/version.php ]]; then
  wp_root core download
  chmod -R a+rX /var/www/html
fi
wp_root core verify-checksums
chmod 755 /var/www/html
install -d -o apache -g apache -m 755 wp-content/uploads

app_password_file=/etc/novatrix-v45/database-password
if [[ ! -s $app_password_file ]]; then
  openssl rand -hex 24 > "$app_password_file"
fi
db_password=$(<"$app_password_file")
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
CREATE USER IF NOT EXISTS 'wordpress'@'10.0.1.%' IDENTIFIED BY '$db_password' REQUIRE SSL;
ALTER USER 'wordpress'@'10.0.1.%' IDENTIFIED BY '$db_password' REQUIRE SSL;
GRANT ALL PRIVILEGES ON wordpress.* TO 'wordpress'@'10.0.1.%';
SQL
rm -f "$admin_config"

backup_config=/etc/novatrix-v45/backup.cnf
cat > "$backup_config" <<EOF
[client]
host=$db_host
user=wordpress
password=$db_password
ssl-ca=/etc/novatrix-v45/rds-ca.pem
ssl-verify-server-cert
EOF

if [[ ! -f /var/www/html/wp-config.php ]]; then
  cat > wp-config.php <<PHP
<?php
define('DB_NAME', 'wordpress');
define('DB_USER', 'wordpress');
define('DB_PASSWORD', '$db_password');
define('DB_HOST', '$db_host');
define('DB_CHARSET', 'utf8mb4');
define('DB_COLLATE', '');
define('MYSQL_CLIENT_FLAGS', MYSQLI_CLIENT_SSL);
define('DISALLOW_FILE_MODS', true);
define('FORCE_SSL_ADMIN', true);
PHP
  for key in AUTH_KEY SECURE_AUTH_KEY LOGGED_IN_KEY NONCE_KEY \
      AUTH_SALT SECURE_AUTH_SALT LOGGED_IN_SALT NONCE_SALT; do
    printf "define('%s', '%s');\n" "$key" "$(openssl rand -hex 32)" >> wp-config.php
  done
  cat >> wp-config.php <<'PHP'
$table_prefix = 'wp_';
require_once __DIR__ . '/wp-settings.php';
PHP
fi
chown root:apache wp-config.php
chmod 640 wp-config.php
unset db_password
if ! wp_root core is-installed; then
  login=/root/novatrix-v45-admin
  if [[ ! -s $login ]]; then openssl rand -hex 24 > "$login"; fi
  wp_root core install --url="$site_url" --title='Novatrix AB' \
    --admin_user=novatrixadmin --admin_email=lab@example.invalid \
    --skip-email --admin_password="$(<"$login")"
fi

httpd -t
systemctl enable --now php-fpm httpd
systemctl reload httpd
