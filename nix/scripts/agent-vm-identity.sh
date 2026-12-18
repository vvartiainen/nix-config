#!/usr/bin/env bash
# Saves and restores what identifies the VM to its clients: the SSH host
# keys, the Tailscale node state and T3 Code's environment ID. A recreated VM
# that gets them back is the same host to Rex, T3 Code and the tailnet, so
# nothing reports a changed host key or a different machine and the node
# needs no new enrolment. The archive holds private keys and stays in ~/.ssh,
# which agent sandboxes cannot read.
set -euo pipefail

action=${1:?usage: agent-vm-identity.sh save|restore}
archive=${AGENT_VM_IDENTITY:-$HOME/.ssh/agent-vm-identity.tar}
known_hosts=${AGENT_VM_KNOWN_HOSTS:-$HOME/.ssh/known_hosts.agent-vm}
guest() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 agent-vm "$@"
}
# Runs a script as root in the guest, leaving stdin and stdout for the archive.
guest_root() {
  guest "sudo sh -c $(printf '%q' "$1")"
}

# These run in the guest, so their variables expand there.
# shellcheck disable=SC2016
save_script='
  set -eu
  cd /
  set -- etc/ssh/ssh_host_*_key etc/ssh/ssh_host_*_key.pub
  for file in var/lib/tailscale/tailscaled.state \
    home/agent/.t3/userdata/environment-id; do
    if [ -f "$file" ]; then set -- "$@" "$file"; fi
  done
  tar -cf - "$@"
'
# shellcheck disable=SC2016
restore_script='
  set -eu
  systemctl stop tailscaled
  # T3 Code reads its environment ID at start. Stop a server the desktop app
  # started over SSH; the app or the t3code service starts the next one.
  for file in /home/agent/.t3/ssh-launch/*/pid; do
    [ -e "$file" ] || continue
    pid=$(cat "$file")
    kill "$pid" 2>/dev/null || continue
    for _ in $(seq 20); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.5
    done
  done
  # tar would create missing parents as root.
  [ -d /home/agent/.t3 ] || install -d -o agent -g agent /home/agent/.t3
  [ -d /home/agent/.t3/userdata ] ||
    install -d -o agent -g agent -m 0700 /home/agent/.t3/userdata
  tar -C / -xpf -
  systemctl start tailscaled
  systemctl restart ssh
'

case $action in
save)
  umask 077
  stage=$(mktemp "$archive.XXXXXX")
  trap 'rm -f "$stage"' EXIT
  guest_root "$save_script" >"$stage"
  # An interrupted transfer must not replace a good archive. No pipe here:
  # a reader that stops early would fail tar under pipefail.
  tar -tf "$stage" etc/ssh/ssh_host_ed25519_key >/dev/null
  mv "$stage" "$archive"
  echo "Saved the agent VM's identity to $archive."
  ;;
restore)
  if [ ! -f "$archive" ]; then
    echo "No saved agent VM identity; keeping the one this VM generated."
    exit 0
  fi
  # Only a new guest gets the archive. On the VM it came from, it could
  # put an older Tailscale state over the current one.
  key=etc/ssh/ssh_host_ed25519_key.pub
  if [ "$(tar -xOf "$archive" "$key")" = "$(guest cat "/$key")" ]; then
    echo "The agent VM already has its saved identity."
    exit 0
  fi
  guest_root "$restore_script" <"$archive"
  # The file holds the key this VM generated at first boot. The next
  # connection records the restored one.
  rm -f "$known_hosts"
  echo "Restored the agent VM's identity from $archive."
  "$(dirname "$0")/agent-vm-wait.sh"
  ;;
*)
  echo "usage: agent-vm-identity.sh save|restore" >&2
  exit 2
  ;;
esac
