# shellcheck shell=bash
# Run betterleaks ($BETTERLEAKS) with a throwaway HOME when its cache is not
# writable. Its regex engine caches compiled native code under
# ~/Library/Caches, which the sandboxes block; a per-run cache can't be
# poisoned for later runs outside the sandbox. Outside a sandbox, the user's
# own cache stays in use.
if probe=$(mktemp -d "$HOME/Library/Caches/betterleaks-probe.XXXXXX" 2>/dev/null); then
  rmdir "$probe"
  exec "$BETTERLEAKS" "$@"
fi
home=$(mktemp -d "${TMPDIR:-/tmp}/betterleaks.XXXXXX")
trap 'rm -rf "$home"' EXIT
# Git scans still read the user's Git config.
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HOME="$home" "$BETTERLEAKS" "$@"
