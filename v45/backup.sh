#!/usr/bin/env bash
set -euo pipefail
umask 077

bucket=$1
region=$2
backup=$(mktemp)
trap 'rm -f "$backup"' EXIT

mariadb-dump --defaults-extra-file=/etc/novatrix-v45/backup.cnf \
  --single-transaction --quick --no-tablespaces wordpress | gzip > "$backup"
gzip -t "$backup"
key="database/wordpress-$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
aws --region "$region" s3 cp "$backup" "s3://$bucket/$key" \
  --content-type application/gzip --only-show-errors
printf '%s\n' "$key"
