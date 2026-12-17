#!/usr/bin/env bash
# Provisions the `agent-vm` WSL distribution. Runs as root in the guest and
# is safe to repeat. Lima does the first half on the Mac: the user, sudo and
# the SSH server. The second half is the Mac guest's own provision script.
#
# usage: guest-setup.sh PUBLIC_KEY
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=nix/scripts/wsl/lib.sh
. "$here/lib.sh"

public_key=${1:?usage: guest-setup.sh PUBLIC_KEY}
user=agent

if ! id "$user" >/dev/null 2>&1; then
  useradd --create-home --uid 1000 --shell /bin/bash "$user"
fi
sudoers="$user ALL=(ALL) NOPASSWD:ALL"
if [ "$(cat /etc/sudoers.d/90-agent 2>/dev/null)" != "$sudoers" ]; then
  (umask 0227 && printf '%s\n' "$sudoers" >/etc/sudoers.d/90-agent)
fi

write_wsl_conf agent-vm "$user"

# Windows starts `sshd -i` on a pipe for each connection (agent-vm.ps1), so
# the server needs host keys but no listening socket.
if ! command -v sshd >/dev/null || ! command -v curl >/dev/null; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends openssh-server ca-certificates curl git
fi
systemctl disable --now ssh.service ssh.socket >/dev/null 2>&1 || true
ssh-keygen -A >/dev/null
install -d -m 0755 /run/sshd
printf 'd /run/sshd 0755 root root -\n' >/etc/tmpfiles.d/agent-vm-sshd.conf

ssh_dir=/home/$user/.ssh
install -d -o "$user" -g "$user" -m 0700 "$ssh_dir"
printf '%s\n' "$public_key" >"$ssh_dir/authorized_keys"
chown "$user:$user" "$ssh_dir/authorized_keys"
chmod 0600 "$ssh_dir/authorized_keys"

# The Mac guest's script sets these on every boot. WSL has no boot hook, so
# systemd applies them.
printf '%s\n' \
  'fs.inotify.max_user_watches=1048576' \
  'fs.inotify.max_user_instances=8192' >/etc/sysctl.d/90-agent-vm.conf

# Docker, Nix, zsh, lingering and tailscaled, as on the Mac.
provision=$(mktemp)
trap 'rm -f "$provision"' EXIT
sed "s/{{\.User}}/$user/g" \
  "$src/nix-config/nix/modules/darwin/programs/agent-vm/provision.sh" >"$provision"
bash "$provision"
