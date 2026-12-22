#!/usr/bin/env bash
# dev-shell.sh COMMAND [ARG]...
# Run a command in the pinned Nix shell, or directly if this checkout's shell
# is already active.
#
# Evaluating the flake takes seconds and repeats in every edited checkout. Nix
# can record a shell in a profile and open it again without evaluating, so all
# checkouts share one recording for each version of the files below.
set -euo pipefail
(($#)) || {
  echo "Usage: scripts/dev-shell.sh COMMAND [ARG]..." >&2; exit 2
}
cd "$(dirname "$0")/.."
[[ ${NIX_CONFIG_DEV_ROOT:-} != "$(pwd -P)" ]] || exec "$@"

# Everything that nix/dev-shell.nix reads from this repository.
key=$(git hash-object flake.nix flake.lock nix/dev-shell.nix nix/validation/*.* |
  git hash-object --stdin)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/nix-config/dev-shell
shell=$cache/$key

# The recording is a link into the Nix store, and keeps its tools from being
# garbage collected.
if [[ ! -e $shell ]]; then
  if ! mkdir -p "$cache" || [[ ! -w $cache ]]; then
    echo "Cannot write $cache; evaluating the shell without it." >&2
    exec nix develop --option warn-dirty false --command "$@"
  fi
  find "$cache" -mindepth 1 -maxdepth 1 -mtime +30 -delete
  nix print-dev-env --option warn-dirty false --profile "$shell" >/dev/null
fi
exec nix develop "$shell" --command "$@"
