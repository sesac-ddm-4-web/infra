#!/usr/bin/env bash
set -euo pipefail
: "${AWS_REGION:?Set AWS_REGION}"
: "${RDS_ENDPOINT:?Set the RDS DNS endpoint}"
: "${RDS_ADMIN_SECRET_ARN:?Set the RDS-managed master secret ARN}"
: "${DB_SECRET_ARN:?Set the separate app role secret ARN}"
[[ "$RDS_ENDPOINT" =~ ^[a-z0-9.-]+\.rds\.amazonaws\.com$ ]] \
  || { echo 'Set RDS_ENDPOINT to its DNS hostname, with no port.' >&2; exit 2; }
[[ "$RDS_ADMIN_SECRET_ARN" != "$DB_SECRET_ARN" ]] \
  || { echo 'Use separate master and app credentials.' >&2; exit 2; }
command -v psql >/dev/null || { echo 'Install the PostgreSQL client (psql).' >&2; exit 2; }
dir=$(cd "$(dirname "$0")" && pwd)
source "$dir/rds-ca.env"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

curl -fsSL --retry 2 --max-time 30 "$RDS_CA_URL" -o "$work/ca.pem"
python3 - "$work/ca.pem" "$RDS_CA_SHA256" <<'PY'
import hashlib, pathlib, sys
if hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest() != sys.argv[2]:
    sys.exit("AWS RDS CA checksum has changed; review and update the public CA input.")
PY

# These are held in this process only; no password is passed as a shell argument.
master=$(aws secretsmanager get-secret-value --secret-id "$RDS_ADMIN_SECRET_ARN" --query SecretString --output text)
PGUSER=$(printf '%s' "$master" | python3 -c 'import json,sys; print(json.load(sys.stdin)["username"])')
PGPASSWORD=$(printf '%s' "$master" | python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')
unset master
DB_APP_PASSWORD=$(aws secretsmanager get-secret-value --secret-id "$DB_SECRET_ARN" --query SecretString --output text)
[[ "$DB_APP_PASSWORD" =~ ^[A-Za-z0-9]{16,128}$ ]] \
  || { echo 'The app secret must be a plain 16–128 character alphanumeric string.' >&2; exit 2; }

# libpq connects to the loopback tunnel, but checks the certificate against PGHOST.
export PGHOST="$RDS_ENDPOINT" PGHOSTADDR=127.0.0.1 PGPORT="${LOCAL_DB_PORT:-15432}"
export PGDATABASE=sesac_lab PGSSLMODE=verify-full PGSSLROOTCERT="$work/ca.pem" PGCONNECT_TIMEOUT=5
export PGUSER PGPASSWORD DB_APP_PASSWORD
psql -X -v ON_ERROR_STOP=1 <<'SESAC_ROLE'
\getenv app_password DB_APP_PASSWORD
SET password_encryption = 'scram-sha-256';
SELECT 'CREATE ROLE sesac_app LOGIN' WHERE NOT EXISTS (
  SELECT 1 FROM pg_roles WHERE rolname = 'sesac_app'
)\gexec
ALTER ROLE sesac_app LOGIN PASSWORD :'app_password';
SESAC_ROLE
psql -X -v ON_ERROR_STOP=1 -f "$dir/../../01-ec2/postgres/schema.sql"

# The account the ECS tasks will use must reach the baseline table over TLS.
PGUSER=sesac_app PGPASSWORD="$DB_APP_PASSWORD" psql -X -v ON_ERROR_STOP=1 \
  -c 'SELECT count(*) FROM public.infra_messages;'
unset DB_APP_PASSWORD PGPASSWORD
