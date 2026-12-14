#!/usr/bin/env bash
# The agent client's hook when a turn ends: check what the branch changed.
# Reads the client's JSON on stdin and answers with JSON on stdout. Exit 2
# sends stderr back to the agent for a corrective turn.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
export NO_COLOR=1

log=$(mktemp "${TMPDIR:-/tmp}/agent-stop-hook.XXXXXX")
trap 'rm -f "$log"' EXIT

# A Stop with nothing new since the last passing check (a question, a review)
# does not rerun it.
fingerprint() {
  {
    git rev-parse HEAD
    git diff HEAD --binary
    git ls-files --others --exclude-standard | git hash-object --stdin-paths
    git ls-files --others --exclude-standard
  } | git hash-object --stdin
}

active=$(jq -r '.stop_hook_active // false')
stamp=$(git rev-parse --git-path agent-check-ok)
now=$(fingerprint)
if [[ -f $stamp && $(<"$stamp") == "$now" ]]; then
  printf '{}\n'
  exit 0
fi
if scripts/check.sh changed >"$log" 2>&1; then
  printf '%s\n' "$now" >"$stamp"
  printf '{}\n'
  exit 0
fi
cat "$log" >&2
if [[ $active == true ]]; then
  # One corrective turn only: a missing tool or a failure the agent
  # cannot fix needs the user, not another loop.
  printf '{"systemMessage":"The repository checks still fail after the corrective turn. Report the remaining failures to the user."}\n'
  exit 0
fi
echo 'Repository checks failed. Fix the failures above, rerun them, and update your report.' >&2
exit 2
