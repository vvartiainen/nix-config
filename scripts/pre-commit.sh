#!/usr/bin/env bash
# Whitespace errors, secrets, lint findings and formatting in what the commit
# records. Unformatted files are formatted in the worktree for review; the
# commit stops, because staging them here could take in unstaged edits.
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh
diff_check --cached || failed=1
betterleaks git "${betterleaks_scan[@]}" --pre-commit --staged . || failed=1
mapfile -d '' -t staged < <(git diff --cached --name-only --diff-filter=d -z)
if ((${#staged[@]})); then
  # Lint the index, not the worktree. All of it, so relative Markdown
  # links to unchanged files resolve.
  snapshot=$(mktemp -d)
  trap 'rm -rf "$snapshot"' EXIT
  git checkout-index --all --prefix="$snapshot/"
  (cd "$snapshot" && scripts/lint.sh "${staged[@]}") || failed=1
  # treefmt rejects symlinks and missing files. Format after lint, since
  # this rewrites the snapshot.
  regular=()
  present=()
  for f in "${staged[@]}"; do
    [[ -L $snapshot/$f || ! -f $snapshot/$f ]] || regular+=("$f")
    [[ -L $f || ! -f $f ]] || present+=("$f")
  done
  # treefmt detects changes by size and mtime in whole seconds. Backdate
  # the fresh snapshot so a same-size change still shows.
  ((! ${#regular[@]})) || (cd "$snapshot" && touch -t 200001010000 -- "${regular[@]}")
  if ((${#regular[@]})) && need treefmt &&
    ! (cd "$snapshot" && treefmt --no-cache --walk filesystem --fail-on-change -- "${regular[@]}") >&2; then
    ((! ${#present[@]})) || treefmt --quiet --no-cache -- "${present[@]}" >&2 || true
    fail "format: staged files need formatting, or a formatter failed above. Review the worktree changes, stage them and commit again."
  fi
fi
exit "$failed"
