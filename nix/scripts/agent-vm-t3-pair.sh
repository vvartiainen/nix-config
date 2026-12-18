#!/usr/bin/env bash
# Prints a pairing code for a device to join the VM's T3 Code server. A
# recreated VM has a new signing key and database, so devices paired with
# the old one are refused until they pair again.
#
# With --once it prints the code only the first time a guest has a running
# server, so setup offers it on a new VM and stays quiet afterwards.
set -euo pipefail

once=
if [[ ${1:-} == --once ]]; then
  once=1
  shift
fi
label=${1:-iphone}
# sh, not the guest's login shell: zsh fails on a glob that matches nothing.
# shellcheck disable=SC2029  # The label is quoted for the remote shell here.
ssh agent-vm sh -s -- "$(printf '%q' "$label")" "$once" <<'EOF_REMOTE'
set -eu
label=$1
once=${2:-}
# The marker lives on the guest disk, so a recreated VM starts without it.
marker=~/.local/state/agent-vm/t3-pair-offered
t3=
for file in ~/.t3/runtime/versions/*/.install-complete; do
  [ -e "$file" ] && t3=$(dirname "$file")/t3
done
if [ -n "$once" ]; then
  [ -e "$marker" ] && exit 0
  # Pairing needs the running service; `just agent-vm-t3-restart` offers the
  # code again once the desktop app has installed a runtime.
  [ -n "$t3" ] || exit 0
  systemctl --user is-active --quiet t3code || exit 0
  echo "New VM: scan this code in the T3 Code app to pair your phone."
  echo "To skip, ignore it. For a new code later, run: just agent-vm-t3-pair"
elif [ -z "$t3" ]; then
  echo "No T3 runtime yet. Connect the desktop app once, then try again." >&2
  exit 1
fi
"$t3" pair --base-dir ~/.t3 --tailscale --label "$label"
mkdir -p "$(dirname "$marker")"
: > "$marker"
EOF_REMOTE
