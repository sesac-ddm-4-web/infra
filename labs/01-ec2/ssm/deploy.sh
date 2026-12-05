#!/usr/bin/env bash
set -euo pipefail

sha=${1:-}
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "Expected a full commit SHA" >&2; exit 2; }
source /etc/sesac-api/deploy.conf # Created and owned by root on the instance.
: "${S3_BUCKET:?Set S3_BUCKET in deploy.conf}"

jar=$(mktemp)
trap 'rm -f -- "$jar"' EXIT
AWS_MAX_ATTEMPTS=1 aws s3 cp "s3://$S3_BUCKET/releases/$sha/app.jar" "$jar" \
  --only-show-errors --cli-connect-timeout 5 --cli-read-timeout 12
/usr/local/sbin/sesac-api-activate "$sha" < "$jar"
