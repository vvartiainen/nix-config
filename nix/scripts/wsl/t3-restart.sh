#!/bin/sh
# Stops the guest's T3 Code server, which interrupts its running turns. The
# desktop app starts a new one on its next request, and that one reads the
# current environment: the proxy variables after a first token, or the
# placeholders of a newly granted service. Runs as `agent` in the guest.
set -eu

# The servers the desktop app started over SSH.
for file in ~/.t3/ssh-launch/*/pid; do
  [ -e "$file" ] || continue
  pid=$(cat "$file")
  kill "$pid" 2>/dev/null || continue
  for _ in $(seq 20); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
done

# The tailnet service, where `agentVm.tailnet.enable` is on.
if systemctl --user is-enabled t3code >/dev/null 2>&1; then
  systemctl --user restart t3code
fi
echo "T3 Code server stopped; the desktop app starts a new one when it reconnects."
