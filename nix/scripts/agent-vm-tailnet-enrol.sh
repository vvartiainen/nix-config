#!/usr/bin/env bash
# Enrols the VM as the tagged tailnet node agent-vm with a one-time auth key
# read from stdin. The key reaches the guest on stdin and stays in a private
# temporary file there, never in an argument. An empty key stops here: with
# none, `tailscale up` would wait for an interactive login instead.
set -euo pipefail

# The script runs in the guest, so its variables expand there.
# shellcheck disable=SC2016
ssh agent-vm '
  set -eu
  umask 077
  key=$(mktemp)
  trap "rm -f \"$key\"" EXIT
  cat >"$key"
  if [ ! -s "$key" ]; then
    echo "agent-vm-tailnet-enrol: no auth key on stdin" >&2
    exit 1
  fi
  sudo tailscale up --auth-key="file:$key" --advertise-tags=tag:agent-vm \
    --hostname=agent-vm --operator=agent --accept-dns=false
'
