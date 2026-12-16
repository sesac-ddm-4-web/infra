#!/usr/bin/env bash
set -euo pipefail

lab=$(cd -- "$(dirname -- "$0")" && pwd)
image=${1:-}
mode=${2:-}
[[ "$image" =~ ^ghcr\.io/[a-z0-9_.-]+/[a-z0-9_.-]+:day2$ ]] || {
  echo 'Use your ghcr.io/owner/repo:day2 image.' >&2
  exit 2
}
case "$mode" in
  app) file=compose.app.yml ;;
  compose) file=compose.yml ;;
  *) echo 'Usage: bash watch-release.sh ghcr.io/owner/repo:day2 app|compose' >&2; exit 2 ;;
esac
export APP_IMAGE="$image"
compose=(docker compose --project-name sesac-day2 --env-file "$lab/.env" -f "$lab/$file")
"${compose[@]}" config --quiet
if [[ "$mode" == compose ]]; then
  "${compose[@]}" up -d --wait db
fi

sync_app() {
  docker pull --quiet --platform linux/amd64 "$image" >/dev/null || return 1
  local desired container running
  desired=$(docker image inspect --format '{{.Id}}' "$image") || return 1
  container=$("${compose[@]}" ps -q app) || return 1
  if [[ -n "$container" ]]; then
    running=$(docker inspect --format '{{.Image}}' "$container") || return 1
    [[ "$desired" != "$running" ]] || return 0
  fi
  "${compose[@]}" up -d --no-build --pull never --no-deps app || return 1
  printf '%s · app recreated with %s\n' "$(date '+%H:%M:%S')" "$desired"
}

echo "Watching $image every 15 seconds. Press Ctrl+C to stop."
while true; do
  sync_app || echo 'Image pull or app update failed. Retrying in 15 seconds.' >&2
  sleep 15
done
