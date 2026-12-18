#!/usr/bin/env bash
# Prints a pairing code for a device to join the VM's T3 Code server. A
# recreated VM has a new signing key and database, so devices paired with
# the old one are refused until they pair again.
set -euo pipefail

label=${1:-iphone}
# sh, not the guest's login shell: zsh fails on a glob that matches nothing.
# shellcheck disable=SC2029  # The label is quoted for the remote shell here.
ssh agent-vm sh -s -- "$(printf '%q' "$label")" <<'EOF_REMOTE'
set -eu
t3=
for file in ~/.t3/runtime/versions/*/.install-complete; do
  [ -e "$file" ] && t3=$(dirname "$file")/t3
done
if [ -z "$t3" ]; then
  echo "No T3 runtime yet. Connect the desktop app once, then try again." >&2
  exit 1
fi
exec "$t3" pair --base-dir ~/.t3 --tailscale --label "$1"
EOF_REMOTE
