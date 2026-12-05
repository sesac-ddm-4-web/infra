#!/usr/bin/env bash
# Source this file in an Actions step to use the class SSH account and pinned host key.
set -euo pipefail

[[ "${SSH_HOST:-}" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || { echo "Set EC2_SSH_HOST to a hostname or IPv4 address" >&2; exit 2; }
: "${SSH_PRIVATE_KEY:?Set the EC2_SSH_PRIVATE_KEY environment secret}"
: "${SSH_KNOWN_HOSTS:?Set the EC2_SSH_KNOWN_HOSTS environment secret}"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
umask 077
printf '%s\n' "$SSH_PRIVATE_KEY" > "$work/key"
printf '%s\n' "$SSH_KNOWN_HOSTS" > "$work/known_hosts"
ssh_flags=(-i "$work/key" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes
  -o "UserKnownHostsFile=$work/known_hosts" -o ConnectTimeout=10)
target="sesac-deploy@$SSH_HOST"
