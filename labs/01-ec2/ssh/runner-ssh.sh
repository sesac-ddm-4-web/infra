#!/usr/bin/env bash
# Source this file in an Actions step after assuming the AWS role for Session Manager.
set -euo pipefail

[[ "${INSTANCE_ID:-}" =~ ^i-([0-9a-f]{8}|[0-9a-f]{17})$ ]] || { echo "Set INSTANCE_ID to the lab EC2 instance ID" >&2; exit 2; }
: "${SSH_PRIVATE_KEY:?Set the EC2_SSH_PRIVATE_KEY environment secret}"
: "${SSH_KNOWN_HOSTS:?Set the EC2_SSH_KNOWN_HOSTS environment secret}"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
umask 077
printf '%s\n' "$SSH_PRIVATE_KEY" > "$work/key"
printf '%s\n' "$SSH_KNOWN_HOSTS" > "$work/known_hosts"
ssh_flags=(-i "$work/key" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes
  -o "UserKnownHostsFile=$work/known_hosts" -o ConnectTimeout=30
  -o 'ProxyCommand=aws ssm start-session --target %h --document-name AWS-StartSSHSession --parameters portNumber=%p')
target="sesac-deploy@$INSTANCE_ID"
