#!/usr/bin/env bash
set -euo pipefail

sha=${1:-}
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "Expected a full commit SHA" >&2; exit 2; }
root=/opt/sesac-api
service=sesac-api.service
api=http://127.0.0.1:8080
link="$root/current.jar"

exec 9>"$root/deploy.lock"
flock -n 9 || { echo "A deployment is already in progress" >&2; exit 1; }

staging=$(mktemp -d "$root/.deploy.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT
cat > "$staging/app.jar"
[[ -s "$staging/app.jar" ]] || { echo "JAR content missing" >&2; exit 2; }
chmod 0644 "$staging/app.jar"
digest=$(sha256sum "$staging/app.jar")
release="$root/releases/$sha-${digest%% *}.jar"
if [[ ! -f "$release" ]]; then
  mv "$staging/app.jar" "$release"
fi
previous=$(readlink "$link" || true)

activate() {
  ln -s "$1" "$staging/current.jar" &&
    mv -Tf "$staging/current.jar" "$link"
}

verify() {
  local actual
  # The HTTP checks have a shared deadline so startup cannot block the whole Run Command.
  local deadline=$(( SECONDS + 22 ))
  while (( SECONDS < deadline )); do
    if curl -fs --max-time 2 "$api/health" >/dev/null &&
       actual=$(curl -fs --max-time 2 "$api/version") &&
       [[ "$actual" == "$sha" ]]; then
      return 0
    fi
    sleep 1
  done
  return 1
}

activate "$release"
if systemctl restart "$service" && verify; then
  printf 'Running release: %s\n' "$sha"
  exit 0
fi

echo "Release $sha failed its checks. Restoring the previous service target." >&2
if [[ -n "$previous" ]]; then
  activate "$previous"
  systemctl restart "$service"
else
  rm -f -- "$link"
  systemctl stop "$service"
fi
exit 1
