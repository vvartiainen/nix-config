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
for pid in $(pgrep -u "$(id -u)" -f 'rex server run' || true); do
  kill "$pid" 2>/dev/null || continue
  for _ in $(seq 20); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
done
systemctl --user restart rex
sleep 3
systemctl --user is-active rex
GUEST
