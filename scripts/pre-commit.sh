#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh
diff_check --cached || failed=1
betterleaks git "${betterleaks_scan[@]}" --pre-commit --staged . || failed=1
mapfile -d '' -t staged < <(git diff --cached --name-only --diff-filter=d -z)
if ((${#staged[@]})); then
  # Lint the whole index, so links to unchanged files resolve.
  snapshot=$(mktemp -d)
  trap 'rm -rf "$snapshot"' EXIT
  git checkout-index --all --prefix="$snapshot/"
  (cd "$snapshot" && scripts/lint.sh "${staged[@]}") || failed=1
  regular=()
  present=()
  for f in "${staged[@]}"; do
    [[ -L $snapshot/$f || ! -f $snapshot/$f ]] || regular+=("$f")
    [[ -L $f || ! -f $f ]] || present+=("$f")
  done
  # treefmt compares size and whole-second mtime: backdate to catch same-size changes.
  ((! ${#regular[@]})) || (cd "$snapshot" && touch -t 200001010000 -- "${regular[@]}")
  if ((${#regular[@]})) && need treefmt &&
    ! (cd "$snapshot" && treefmt --no-cache --walk filesystem --fail-on-change -- "${regular[@]}") >&2; then
    ((! ${#present[@]})) || treefmt --quiet --no-cache -- "${present[@]}" >&2 || true
    fail "format: staged files need formatting, or a formatter failed above. Review the worktree changes, stage them and commit again."
  fi
fi
exit "$failed"
