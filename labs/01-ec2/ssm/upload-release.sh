#!/usr/bin/env bash
set -euo pipefail

: "${S3_BUCKET:?Set the team release bucket}"
sha=${1:-}
jar=${2:-}
[[ "$sha" =~ ^[0-9a-f]{40}$ && -s "$jar" ]] || { echo "Expected a SHA and JAR" >&2; exit 2; }
key="releases/$sha/app.jar"

if output=$(aws s3api put-object --bucket "$S3_BUCKET" --key "$key" \
    --body "$jar" --if-none-match '*' 2>&1); then
  echo "Uploaded $key"
elif [[ "$output" == *'(PreconditionFailed)'* ]]; then
  echo "Reusing the existing JAR for $sha"
else
  printf '%s\n' "$output" >&2
  exit 1
fi
