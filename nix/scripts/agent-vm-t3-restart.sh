#!/usr/bin/env bash
# Restarts the VM's t3code service on the newest T3 runtime: after a desktop
# app update, or to take ~/.t3 over from a server the desktop app started
# over SSH. Stopping that server interrupts its running turns.
set -euo pipefail

# sh, not the guest's login shell: zsh fails on a glob that matches nothing.
ssh agent-vm sh -s <<'EOF'
set -eu
# The service does not retry while another server owns ~/.t3, so wait for
# each one to exit before restarting it.
for file in ~/.t3/ssh-launch/*/pid; do
  [ -e "$file" ] || continue
  pid=$(cat "$file")
  kill "$pid" 2>/dev/null || continue
  for _ in $(seq 20); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
done
systemctl --user restart t3code
sleep 5
systemctl --user is-active t3code
EOF
