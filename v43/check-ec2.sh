#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    printf 'Användning: bash check-ec2.sh BUCKET FUNKTIONS_ARN\n' >&2
    exit 2
fi

bucket=$1
function_arn=$2
region=$(cut -d : -f 4 <<<"$function_arn")
export AWS_PAGER=

temp_dir=$(mktemp -d)
trap 'rm -f -- "$temp_dir/preview" "$temp_dir/internal" "$temp_dir/error" "$temp_dir/result"; rmdir -- "$temp_dir"' EXIT

caller=$(aws sts get-caller-identity --region "$region" --query Arn --output text)
[[ "$caller" == *:assumed-role/* ]] || { printf 'En IAM roll måste vara aktiv.\n' >&2; exit 1; }
printf 'Identitet: tillfällig session för EC2 rollen\n'

aws s3api get-object --region "$region" --bucket "$bucket" \
    --key development/preview.txt "$temp_dir/preview" >/dev/null
grep -qF 'Novatrix testfil' "$temp_dir/preview"
printf 'Tillåtet: EC2 läser development/preview.txt\n'

if aws s3api get-object --region "$region" --bucket "$bucket" \
    --key internal/status.txt "$temp_dir/internal" >"$temp_dir/error" 2>&1; then
    printf 'Oväntat: EC2 kunde läsa den interna filen.\n' >&2
    exit 1
fi
grep -qF 'AccessDenied' "$temp_dir/error" || { cat "$temp_dir/error" >&2; exit 1; }
printf 'Nekat: EC2 läser inte internal/status.txt direkt\n'

metadata=$(aws lambda invoke --region "$region" --function-name "$function_arn" \
    --query '[StatusCode, FunctionError]' --output text "$temp_dir/result")
read -r status_code function_error <<<"$metadata"
[[ "$status_code" == 200 && "$function_error" == None ]]
grep -Eq '"status"[[:space:]]*:[[:space:]]*"novatrix-ok"' "$temp_dir/result"
printf 'Tillåtet: EC2 anropar Lambda som läser status från S3\n'
cat "$temp_dir/result"
printf '\n'
