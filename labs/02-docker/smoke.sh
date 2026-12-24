#!/usr/bin/env bash
set -euo pipefail

# Run on an isolated Docker host; the uniquely named Compose project owns test data.
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
export APP_REVISION
APP_REVISION=$(git rev-parse HEAD)
export APP_PORT=${APP_PORT:-18082}
export POSTGRES_PASSWORD=ephemeral-lab-ci-admin
export DB_PASSWORD=ephemeral-lab-ci-app
export APP_IMAGE="sesac-infra:dockerfile-ci-$$"
jib_image='sesac-infra:jib'
project="sesac-day2-smoke-${GITHUB_RUN_ID:-$$}"
compose=(docker compose --project-name "$project" --env-file /dev/null -f labs/02-docker/compose.yml)
base="http://127.0.0.1:$APP_PORT"

cleanup() {
  local status=$?
  if ((status != 0)); then
    "${compose[@]}" ps || true
    "${compose[@]}" logs --tail=100 || true
  fi
  "${compose[@]}" down -v >/dev/null 2>&1 || true
  return "$status"
}
trap cleanup EXIT

wait_for_app() {
  for _ in {1..35}; do
    if curl -fsS --max-time 2 "$base/health" > /dev/null 2>&1; then
      test "$(curl -fsS "$base/version")" = "$APP_REVISION"
      return
    fi
    sleep 2
  done
  echo "Spring did not become ready" >&2
  return 1
}

has_message() {
  curl -fsS "$base/api/messages" | python3 -c \
    'import json,sys; assert any(m["body"] == "day2-persisted-message" for m in json.load(sys.stdin))'
}

"${compose[@]}" config --quiet
"${compose[@]}" up -d --build --wait --wait-timeout 90
wait_for_app
curl -fsS "$base/" | grep 'id="message-form"' > /dev/null
test "$(docker image inspect --format '{{.Config.User}}' "$APP_IMAGE")" = '10001:10001'
"${compose[@]}" exec -T db psql -U postgres -d sesac_lab -Atqc \
  "SELECT NOT rolsuper FROM pg_roles WHERE rolname='sesac_app'" | grep -qx t
curl -fsS -H 'Content-Type: application/json' -d '{"body":"day2-persisted-message"}' "$base/api/messages"
has_message

# Tear down the containers, then attach new containers to the existing named volume.
"${compose[@]}" down
"${compose[@]}" up -d --no-build --wait --wait-timeout 90
wait_for_app
has_message

# Build a second image from the same code without using a Dockerfile.
docker pull eclipse-temurin:21-jre-jammy
(cd backend && ./gradlew --no-daemon "-PappRevision=$APP_REVISION" \
  -Djib.from.image=docker://eclipse-temurin:21-jre-jammy jibDockerBuild)
test "$(docker image inspect --format '{{.Config.User}}' "$jib_image")" = '10001:10001'

APP_IMAGE="$jib_image" "${compose[@]}" up -d --no-build --force-recreate app
wait_for_app
curl -fsS "$base/" | grep 'id="message-form"' > /dev/null
has_message
echo 'Dockerfile, Jib, PostgreSQL app role, and Compose volume persistence passed.'
