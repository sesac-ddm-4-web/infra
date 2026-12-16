#!/usr/bin/env bash
set -euo pipefail

if (( $# != 0 )); then
  [[ $# == 2 && $1 =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ && $2 =~ ^(v1|[0-9a-f]{40})$ ]] \
    || { echo 'Usage: sesac-api-deploy < app.jar OR sesac-api-deploy BUCKET RELEASE' >&2; exit 2; }
fi

root=/opt/sesac-api
service=sesac-api.service
current="$root/current.jar"

exec 9>"$root/deploy.lock"
flock -n 9 || { echo 'A deployment is already in progress.' >&2; exit 1; }

staging=$(mktemp -d "$root/.deploy.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
if (( $# == 0 )); then
  cat > "$staging/app.jar"
else
  echo "Downloading releases/$2/app.jar from S3"
  AWS_MAX_ATTEMPTS=1 aws s3 cp "s3://$1/releases/$2/app.jar" "$staging/app.jar" \
    --only-show-errors --cli-connect-timeout 5 --cli-read-timeout 12
fi
[[ -s "$staging/app.jar" ]] || { echo 'JAR content missing.' >&2; exit 2; }
chmod 0644 "$staging/app.jar"

if [[ -f "$current" ]]; then
  cp -p -- "$current" "$staging/previous.jar"
fi
mv -Tf -- "$staging/app.jar" "$current"

healthy() {
  local deadline=$(( SECONDS + 30 ))
  echo 'Waiting up to 30 seconds for /health.'
  while (( SECONDS < deadline )); do
    if systemctl is-active --quiet "$service" && curl -fs --max-time 2 http://127.0.0.1:8080/health >/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}

if systemctl restart "$service" && healthy; then
  echo 'App is UP.'
  exit 0
fi

echo 'The app did not become healthy. Restoring the previous JAR if available.' >&2
echo "On the EC2 instance, check: sudo journalctl -u $service -b -n 60 --no-pager" >&2
if [[ -f "$staging/previous.jar" ]]; then
  mv -Tf -- "$staging/previous.jar" "$current"
  systemctl restart "$service"
else
  systemctl stop "$service"
  rm -f -- "$current"
fi
exit 1
