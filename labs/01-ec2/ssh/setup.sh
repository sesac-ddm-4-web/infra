#!/usr/bin/env bash
set -euo pipefail

host=${1:-}
[[ $# == 1 && "$host" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] \
  || { echo 'Usage: bash labs/01-ec2/ssh/setup.sh EC2_PUBLIC_IPV4' >&2; exit 2; }

ssh_dir=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(git -C "$ssh_dir" remote get-url origin)
repo=${repo/#git@github.com:/https://github.com/}
[[ "$repo" =~ ^https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] \
  || { echo 'Set origin to your public GitHub lab repository.' >&2; exit 2; }

deploy_home=/home/sesac-deploy
authorized_keys="$deploy_home/.ssh/authorized_keys"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
read -r -p '공개 키 (기존 등록을 유지하려면 Enter): ' public_key
if [[ -n "$public_key" ]]; then
  [[ "$public_key" == 'ssh-ed25519 '* ]] \
    || { echo 'Paste the ssh-ed25519 line from key.pub.' >&2; exit 2; }
  printf '%s\n' "$public_key" > "$work/key.pub"
  ssh-keygen -lf "$work/key.pub" >/dev/null
else
  sudo test -s "$authorized_keys" \
    || { echo 'Paste the public key generated in CloudShell.' >&2; exit 2; }
fi

id sesac-deploy >/dev/null 2>&1 || sudo useradd -m -s /bin/bash sesac-deploy
if ! sudo test -d "$deploy_home/infra/.git"; then
  sudo -u sesac-deploy -H git clone -b main "$repo" "$deploy_home/infra"
fi
if [[ -n "$public_key" ]]; then
  sudo install -d -o sesac-deploy -g sesac-deploy -m 0700 "$deploy_home/.ssh"
  sudo install -o sesac-deploy -g sesac-deploy -m 0600 "$work/key.pub" "$authorized_keys"
fi

printf '%s\n' 'sesac-deploy ALL=(root) NOPASSWD: /usr/local/sbin/sesac-api-deploy' > "$work/sudoers"
sudo visudo -cf "$work/sudoers" >/dev/null
sudo install -m 0440 "$work/sudoers" /etc/sudoers.d/sesac-deploy

printf '%s\n' 'AuthenticationMethods publickey' 'PermitRootLogin no' > "$work/sshd.conf"
sudo install -m 0644 "$work/sshd.conf" /etc/ssh/sshd_config.d/00-sesac-lab.conf
sudo sshd -t
ssh_settings=$(sudo sshd -T -C 'user=sesac-deploy,host=localhost,addr=127.0.0.1')
if ! grep -Fxq 'authenticationmethods publickey' <<< "$ssh_settings" ||
    ! grep -Fxq 'permitrootlogin no' <<< "$ssh_settings"; then
  echo 'Check the effective SSH settings before opening port 22.' >&2
  exit 1
fi
sudo systemctl enable --now sshd
sudo systemctl reload sshd
printf 'EC2_SSH_KNOWN_HOSTS 값\n'
sudo awk -v host="$host" '{print host, $1, $2}' /etc/ssh/ssh_host_ed25519_key.pub
