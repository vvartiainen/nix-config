# shellcheck shell=bash
# The cache holds native code, so a sandboxed run gets a throwaway HOME, never a shared cache.
if probe=$(mktemp -d "$HOME/Library/Caches/betterleaks-probe.XXXXXX" 2>/dev/null); then
  rmdir "$probe"
  exec "$BETTERLEAKS" "$@"
fi
home=$(mktemp -d "${TMPDIR:-/tmp}/betterleaks.XXXXXX")
trap 'rm -rf "$home"' EXIT
# Git scans still read the user's Git config.
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HOME="$home" "$BETTERLEAKS" "$@"
