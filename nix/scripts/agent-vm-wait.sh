#!/usr/bin/env bash
# Waits until a started VM is ready for setup: SSH answers, first-boot
# provisioning has finished and the proxy tunnel is up.
set -euo pipefail

deadline=$((SECONDS + ${AGENT_VM_WAIT_SECONDS:-900}))
guest() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 agent-vm "$@"
}
wait_for() {
  local label=$1
  shift
  until "$@" >/dev/null 2>&1; do
    if ((SECONDS >= deadline)); then
      echo "Timed out waiting for $label. See /var/log/agent-vm.log." >&2
      exit 1
    fi
    sleep 5
  done
}

echo "Waiting for the agent VM..."
wait_for "SSH" guest true
# cloud-init reports a network wait error on this guest although
# provisioning completes, so judge it by what provisioning installs.
guest 'cloud-init status --wait' >/dev/null 2>&1 || true
wait_for "provisioning" guest 'command -v nix docker'
wait_for "the proxy tunnel" guest 'curl -s -o /dev/null -m 3 http://127.0.0.1:3128/'
echo "The agent VM is ready."
