#!/usr/bin/env bash
# dev-shell.sh COMMAND [ARG]...
# Run a command in the pinned Nix shell, or directly if this checkout's shell
# is already active.
#
# Evaluating the flake takes seconds and repeats in every edited checkout, so
# all checkouts share one recording for each version of the files below. It is
# a script that loads the shell's environment and runs a command. `nix develop`
# can open a recorded shell too, but looks up nixpkgs online each time.
set -euo pipefail
(($#)) || {
  echo "Usage: scripts/dev-shell.sh COMMAND [ARG]..." >&2; exit 2
}
cd "$(dirname "$0")/.."
[[ ${NIX_CONFIG_DEV_ROOT:-} != "$(pwd -P)" ]] || exec "$@"

# This script and everything that nix/dev-shell.nix reads from this repository.
key=$(git hash-object scripts/dev-shell.sh flake.nix flake.lock nix/dev-shell.nix nix/validation/*.* |
  git hash-object --stdin)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/nix-config/dev-shell
shell=$cache/$key

# The profile is a link into the Nix store that keeps the shell's tools from
# being garbage collected.
if [[ ! -e $shell || ! -x $shell.sh ]]; then
  if ! mkdir -p "$cache" || [[ ! -w $cache ]]; then
    echo "Cannot write $cache; evaluating the shell without it." >&2
    exec nix develop --option warn-dirty false --command "$@"
  fi
  find "$cache" -mindepth 1 -maxdepth 1 -mtime +30 -delete
  environment=$(nix print-dev-env --option warn-dirty false --profile "$shell")
  # Keep the caller's temporary directory. Nix makes a new one for each command,
  # never deletes it, and its path is too long for some Unix sockets.
  environment=$(sed -E '/^export (NIX_BUILD_TOP|TMP|TMPDIR|TEMP|TEMPDIR)=/d' <<<"$environment")
  # It needs the shell's own Bash; the one in macOS is too old.
  bash=$(sed -n "s/^BASH='\(.*\)'$/\1/p" <<<"$environment")
  recording=$(mktemp "$cache/recording.XXXXXX")
  # shellcheck disable=SC2016 # The recording expands its own arguments.
  printf '#!%s\n%s\nexec "$@"\n' "$bash" "$environment" >"$recording"
  chmod +x "$recording"
  mv "$recording" "$shell.sh"
fi
exec "$shell.sh" "$@"
