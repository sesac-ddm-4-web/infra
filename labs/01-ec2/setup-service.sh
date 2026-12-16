#!/usr/bin/env bash
set -euo pipefail

[[ $EUID == 0 ]] || { echo 'Run with sudo bash.' >&2; exit 2; }
lab=$(cd -- "$(dirname -- "$0")" && pwd)
jar="$lab/../../backend/build/libs/app.jar"
[[ -s "$jar" ]] || { echo 'Build app.jar in 0A first.' >&2; exit 2; }
[[ -s /etc/sesac-api/api.env ]] || { echo 'Run postgres/setup.sh first.' >&2; exit 2; }

id sesac-api >/dev/null 2>&1 || useradd --system --no-create-home --shell /sbin/nologin sesac-api
install -d -m 0755 /opt/sesac-api
install -m 0755 "$lab/ssm/deploy.sh" /usr/local/sbin/sesac-api-deploy
install -m 0644 "$lab/ssm/sesac-api.service" /etc/systemd/system/sesac-api.service
systemctl daemon-reload
systemctl enable sesac-api.service
/usr/local/sbin/sesac-api-deploy < "$jar"
