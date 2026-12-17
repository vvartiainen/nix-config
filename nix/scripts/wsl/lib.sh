#!/usr/bin/env bash
# Shared by the scripts that run inside the WSL distributions. Windows syncs
# this repository, the host data and the private flake inputs to $src before
# each run (agent-vm.ps1), so the distributions need no Forgejo access.

# shellcheck disable=SC2034  # read by the scripts that source this file
src=/var/lib/nix-config-src
flake="path:$src/nix-config"

# Prints the flake flags that replace the host data and each synced private
# input, one per line.
flake_overrides() {
  printf '%s\n' --override-input host "path:$src/host"
  local input
  for input in "$src"/inputs/*/; do
    [ -d "$input" ] || continue
    printf '%s\n' --override-input "$(basename "$input")" "path:${input%/}"
  done
}

# Prints the guest's proxy client name and the proxy's HOST:PORT from the
# Home Manager configuration.
proxy_endpoint() {
  local overrides errors
  mapfile -t overrides < <(flake_overrides)
  errors=$(mktemp)
  # Nix reports the overridden inputs on every run; show that only on failure.
  # shellcheck disable=SC2016  # a Nix expression, not a shell string
  if ! nix eval --raw "${overrides[@]}" \
    "$flake#homeConfigurations.agent-vm.config.agentVm.proxy" \
    --apply 'proxy: "${proxy.client} ${proxy.host}:${toString proxy.port}\n"' 2>"$errors"; then
    cat "$errors" >&2
    rm -f "$errors"
    return 1
  fi
  rm -f "$errors"
}

# Writes /etc/wsl.conf for a distribution that Windows only reaches through
# `wsl.exe`: no Windows programs on PATH and no drive mounts.
write_wsl_conf() {
  local hostname=$1 user=$2 conf
  conf="[boot]
systemd=true

[user]
default=$user

[network]
hostname=$hostname

# The guest starts no Windows programs and sees no Windows drives. Root in
# the guest can undo both, so this stops accidents, not a determined process.
[interop]
enabled=false
appendWindowsPath=false

[automount]
enabled=false
mountFsTab=false"
  if [ "$(cat /etc/wsl.conf 2>/dev/null)" != "$conf" ]; then
    printf '%s\n' "$conf" >/etc/wsl.conf
    echo "wsl.conf changed: restart $hostname"
  fi
}

write_nix_conf() {
  local conf=$1
  if [ "$(cat /etc/nix/nix.conf 2>/dev/null)" != "$conf" ]; then
    printf '%s\n' "$conf" >/etc/nix/nix.conf
    systemctl restart nix-daemon
  fi
}
