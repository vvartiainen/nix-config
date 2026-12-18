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
# Without the tailnet module there is no service, and the desktop app starts
# the next server itself. The service also waits for a runtime, which the
# desktop app installs on its first SSH connection.
if ! systemctl --user cat t3code >/dev/null 2>&1; then
  echo "No t3code service; the desktop app starts T3 Code on its next connection."
  exit 0
fi
found=
for file in ~/.t3/runtime/versions/*/.install-complete; do
  [ -e "$file" ] && found=1
done
if [ -z "$found" ]; then
  echo "No T3 runtime yet. Connect the desktop app once, then run: just agent-vm-t3-restart"
  exit 0
fi
systemctl --user restart t3code
sleep 5
systemctl --user is-active t3code
EOF
