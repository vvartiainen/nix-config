#!/usr/bin/env bash
set -euo pipefail
(($#)) || {
  echo "Usage: scripts/dev-shell.sh COMMAND [ARG]..." >&2; exit 2
}
cd "$(dirname "$0")/.."
[[ ${NIX_CONFIG_DEV_ROOT:-} != "$(pwd -P)" ]] || exec "$@"

# Must cover everything nix/dev-shell.nix reads from this repository.
key=$(git hash-object scripts/dev-shell.sh flake.nix flake.lock nix/dev-shell.nix nix/validation/*.* |
  git hash-object --stdin)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/nix-config/dev-shell
shell=$cache/$key

if [[ ! -e $shell || ! -x $shell.sh ]]; then
  if ! mkdir -p "$cache" || [[ ! -w $cache ]]; then
    echo "Cannot write $cache; evaluating the shell without it." >&2
    exec nix develop --option warn-dirty false --command "$@"
  fi
  find "$cache" -mindepth 1 -maxdepth 1 -mtime +30 -delete
  environment=$(nix print-dev-env --option warn-dirty false --profile "$shell")
  # Keep the caller's TMPDIR: Nix's is never deleted and too long for Unix sockets.
  environment=$(sed -E '/^export (NIX_BUILD_TOP|TMP|TMPDIR|TEMP|TEMPDIR)=/d' <<<"$environment")
  # The shell's own Bash: the one in macOS is too old.
  bash=$(sed -n "s/^BASH='\(.*\)'$/\1/p" <<<"$environment")
  recording=$(mktemp "$cache/recording.XXXXXX")
  # shellcheck disable=SC2016
  printf '#!%s\n%s\nexec "$@"\n' "$bash" "$environment" >"$recording"
  chmod +x "$recording"
  mv "$recording" "$shell.sh"
fi
exec "$shell.sh" "$@"
