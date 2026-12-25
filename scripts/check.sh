#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh

if [[ ${1:-} == changed ]]; then
  [[ $# == 1 ]] || usage "just check changed"
  changed=$(changed_files)
  tested=()
  if grep -v -E '^dotfiles/yazi/(flavors|plugins)/' <<<"$changed" |
    grep -q -E '^(dotfiles|nix|tests|scripts/host)/|^(flake\.nix|flake\.lock|justfile|ruff\.toml|package\.json|pnpm-(lock|workspace)\.yaml|tsconfig\.json|scripts/behavior-tests\.py)$'; then
    tested+=(config)
  fi
  linted=("${tested[@]}" repo)
else
  (($#)) || set -- "${parts[@]}"
  for part; do
    [[ " ${parts[*]} " == *" $part "* ]] ||
      usage "just check [config|repo]... or just check changed"
  done
  linted=("$@")
  tested=("$@")
fi

broken=()
echo "== format" >&2
if need treefmt && ! treefmt --fail-on-change >&2; then
  fail "format: treefmt reformatted the files above; review them and run the check again."
fi
((! failed)) || broken+=(format)
echo "== lint: ${linted[*]}" >&2
scripts/lint.sh "${linted[@]}" >&2 || broken+=(lint)
if [[ " ${linted[*]} " == *" config "* ]]; then
  echo "== typecheck" >&2
  just typecheck >&2 || broken+=(typecheck)
fi
if ((${#tested[@]})); then
  echo "== unit: ${tested[*]}" >&2
  scripts/unit.sh "${tested[@]}" >&2 || broken+=(unit)
fi

if ((${#broken[@]})); then
  echo "check failed: ${broken[*]}" >&2
  exit 1
fi
echo "check passed: ${linted[*]}" >&2
