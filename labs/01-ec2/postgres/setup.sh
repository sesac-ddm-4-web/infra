#!/usr/bin/env bash
set -euo pipefail

[[ $EUID == 0 ]] || { echo 'Run with sudo bash.' >&2; exit 2; }
schema=$(cd -- "$(dirname -- "$0")" && pwd)/schema.sql
cd /
systemctl is-active --quiet postgresql || { echo 'Start PostgreSQL first.' >&2; exit 2; }
psql_admin=(runuser -u postgres -- psql -X -v ON_ERROR_STOP=1)
[[ $("${psql_admin[@]}" -Atqc 'SHOW listen_addresses') == localhost ]] \
  || { echo 'This lab expects PostgreSQL to listen on localhost only.' >&2; exit 2; }

# Put the lab rule ahead of the default TCP authentication rules.
hba=$("${psql_admin[@]}" -Atqc 'SHOW hba_file')
rule='host sesac_lab sesac_app 127.0.0.1/32 scram-sha-256'
if ! grep -Fxq "$rule" "$hba"; then
  sed -i "1i$rule" "$hba"
fi
systemctl reload postgresql

"${psql_admin[@]}" <<'SQL'
SELECT 'CREATE ROLE sesac_app LOGIN' WHERE NOT EXISTS
  (SELECT 1 FROM pg_roles WHERE rolname = 'sesac_app')
\gexec
SELECT 'CREATE DATABASE sesac_lab' WHERE NOT EXISTS
  (SELECT 1 FROM pg_database WHERE datname = 'sesac_lab')
\gexec
SQL
"${psql_admin[@]}" -d sesac_lab -f - < "$schema"

install -d -m 0700 /etc/sesac-api
config=/etc/sesac-api/api.env
if [[ ! -f "$config" ]]; then
  password=$(openssl rand -hex 24)
  pending=$(mktemp /etc/sesac-api/api.env.XXXXXXXX)
  trap 'rm -f -- "$pending"' EXIT
  cat > "$pending" <<ENV
SPRING_PROFILES_ACTIVE=postgres
DB_URL='jdbc:postgresql://127.0.0.1:5432/sesac_lab?connectTimeout=3&socketTimeout=5'
DB_USER=sesac_app
DB_PASSWORD=$password
ENV
  printf "SET password_encryption = 'scram-sha-256';\nALTER ROLE sesac_app PASSWORD '%s';\n" "$password" \
    | "${psql_admin[@]}"
  mv -- "$pending" "$config"
fi

echo 'PostgreSQL setup complete.'
