#!/usr/bin/env bash
set -euo pipefail

# The official image has created sesac_lab and the bootstrap administrator.
# Keep the application on the same least-privilege role used in day one.
: "${DB_PASSWORD:?Provide an application database password}"
psql --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -v ON_ERROR_STOP=1 <<'SQL'
\getenv app_password DB_PASSWORD
CREATE ROLE sesac_app LOGIN PASSWORD :'app_password';
SQL
