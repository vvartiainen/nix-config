#!/usr/bin/env bash
# Hands Rex in the VM over to its user service. The Mac app starts its own
# server on the first SSH connection, which holds the socket and has no
# tailnet listener, so the service cannot start. Stopping that server ends
# the terminals running in it. A service that already runs is left alone.
set -euo pipefail

# sh, not the guest's login shell: zsh fails on a glob that matches nothing.
ssh agent-vm sh -s <<'GUEST'
set -eu
if ! systemctl --user cat rex >/dev/null 2>&1; then
  echo "No rex service in the VM."
  exit 0
fi
if systemctl --user is-active --quiet rex; then
  echo "The rex service already runs."
  exit 0
fi
# A Rex client that finds no server starts its own, and the Mac app polls
# over SSH, so the gap between stopping that server and starting the service
# has to be short. Try again when a client still gets in first.
for attempt in 1 2 3 4 5; do
  # Ends the service's own restart loop, which would otherwise race too.
  systemctl --user stop rex 2>/dev/null || true
  for pid in $(pgrep -u "$(id -u)" -f 'rex server run' || true); do
    kill "$pid" 2>/dev/null || continue
    while kill -0 "$pid" 2>/dev/null; do sleep 0.05; done
  done
  if systemctl --user start rex 2>/dev/null &&
    systemctl --user is-active --quiet rex; then
    echo "The rex service runs."
    exit 0
  fi
done
echo "The rex service did not start; see: journalctl --user -u rex" >&2
exit 1
GUEST
