#!/bin/bash
# Runs as root on every boot; Lima fills in {{.User}}.
set -euo pipefail

if ! command -v docker >/dev/null || ! command -v nix >/dev/null; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends \
    docker.io docker-compose-v2 docker-buildx \
    nix-bin nix-setup-systemd zsh
fi

groups_before=$(id -nG '{{.User}}')
usermod -aG docker,nix-users '{{.User}}'
if [ "$(id -nG '{{.User}}')" != "$groups_before" ]; then
  # On first boot Lima's SSH login starts the user manager before the groups
  # exist. It keeps its old groups, and so would every user service and the
  # agents they run, which then cannot reach the Nix daemon or Docker.
  systemctl try-restart "user@$(id -u '{{.User}}').service"
fi
chsh -s /usr/bin/zsh '{{.User}}'
# User services such as a T3 Code server outlive the SSH session.
loginctl enable-linger '{{.User}}'

nix_conf='experimental-features = nix-command flakes
# The Mac copies unsigned derivations here; the user has sudo anyway.
trusted-users = root {{.User}}
extra-substituters = https://nix-community.cachix.org
extra-trusted-public-keys = nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs='
if [ "$(cat /etc/nix/nix.conf 2>/dev/null)" != "$nix_conf" ]; then
  printf '%s\n' "$nix_conf" >/etc/nix/nix.conf
  systemctl restart nix-daemon
fi

sysctl -q -w fs.inotify.max_user_watches=1048576 fs.inotify.max_user_instances=8192

# Tailscale last, so that its repository being unreachable cannot keep the
# steps above from running. Its apt repository publishes a suite per Ubuntu
# release; the keyring path matches the signed-by entry in the list.
if ! command -v tailscale >/dev/null; then
  # shellcheck source=/dev/null
  suite=https://pkgs.tailscale.com/stable/ubuntu/$(. /etc/os-release && echo "$VERSION_CODENAME")
  fetch() {
    curl -fsSL "$1" -o "$2.part"
    mv "$2.part" "$2"
  }
  fetch "$suite.noarmor.gpg" /usr/share/keyrings/tailscale-archive-keyring.gpg
  fetch "$suite.tailscale-keyring.list" /etc/apt/sources.list.d/tailscale.list
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends tailscale
fi
# The node is enrolled from the Mac (`just agent-vm-tailnet-enrol`).
systemctl enable --now tailscaled
