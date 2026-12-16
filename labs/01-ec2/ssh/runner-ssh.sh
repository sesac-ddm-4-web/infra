#!/usr/bin/env bash
# Source this file in an Actions step before connecting to EC2.
set -euo pipefail

[[ "${EC2_HOST:-}" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || { echo "Set EC2_HOST to the lab EC2 public IPv4 address" >&2; exit 2; }
: "${SSH_PRIVATE_KEY:?Set the EC2_SSH_PRIVATE_KEY environment secret}"
: "${SSH_KNOWN_HOSTS:?Set the EC2_SSH_KNOWN_HOSTS environment secret}"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
umask 077
printf '%s\n' "$SSH_PRIVATE_KEY" > "$work/key"
printf '%s\n' "$SSH_KNOWN_HOSTS" > "$work/known_hosts"
ssh_flags=(-i "$work/key" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes
  -o "UserKnownHostsFile=$work/known_hosts" -o ConnectTimeout=30)
target="sesac-deploy@$EC2_HOST"
