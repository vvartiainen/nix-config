#!/usr/bin/env bash
# Saves and restores what identifies the VM to its clients: the SSH host
# keys and the Tailscale node state. A recreated VM that gets them back is
# the same host to Rex, T3 Code and the tailnet, so nothing reports a changed
# host key and the node needs no new enrolment. The archive holds private
# keys and stays in ~/.ssh, which agent sandboxes cannot read.
set -euo pipefail

action=${1:?usage: agent-vm-identity.sh save|restore}
archive=${AGENT_VM_IDENTITY:-$HOME/.ssh/agent-vm-identity.tar}
known_hosts=${AGENT_VM_KNOWN_HOSTS:-$HOME/.ssh/known_hosts.agent-vm}
guest() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 agent-vm "$@"
}

case $action in
save)
  umask 077
  stage=$(mktemp "$archive.XXXXXX")
  trap 'rm -f "$stage"' EXIT
  # The scripts run in the guest, so their variables expand there.
  # shellcheck disable=SC2016
  guest 'sudo sh -c "
    cd /
    set -- etc/ssh/ssh_host_*_key etc/ssh/ssh_host_*_key.pub
    state=var/lib/tailscale/tailscaled.state
    if [ -f \$state ]; then set -- \"\$@\" \$state; fi
    tar -cf - \"\$@\"
  "' >"$stage"
  # An interrupted transfer must not replace a good archive.
  tar -tf "$stage" | grep -q '^etc/ssh/ssh_host_.*_key$'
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
  # shellcheck disable=SC2016
  guest 'sudo sh -c "
    systemctl stop tailscaled
    tar -C / -xpf -
    systemctl start tailscaled
    systemctl restart ssh
  "' <"$archive"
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
