#!/usr/bin/env bash
# A relative hooksPath follows the active worktree. Another path is kept and
# reported.
set -euo pipefail
hooks=scripts/git-hooks
if [[ ! -x $hooks/pre-commit ]]; then
  echo "Missing executable $hooks/pre-commit" >&2
  exit 1
fi
if current=$(git config --get core.hooksPath); then
  [[ $current != "$hooks" ]] || exit 0
  echo "Keeping custom core.hooksPath '$current'. Ensure it runs $hooks/pre-commit." >&2
  exit 1
else
  status=$?
  [[ $status == 1 ]] || exit "$status"
fi
git config --local core.hooksPath "$hooks"
