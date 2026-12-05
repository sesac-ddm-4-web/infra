#!/usr/bin/env bash
set -euo pipefail

sha=${1:-}
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "Expected a full commit SHA" >&2; exit 2; }
checkout="$HOME/infra"
git -C "$checkout" fetch origin main
git -C "$checkout" merge-base --is-ancestor "$sha" FETCH_HEAD
git -C "$checkout" checkout --detach "$sha"
cd "$checkout/backend"
mkdir -p src/main/resources
printf '%s\n' "$sha" > src/main/resources/version.txt
./gradlew --no-daemon test bootJar
sudo -n /usr/local/sbin/sesac-api-activate "$sha" < build/libs/app.jar
