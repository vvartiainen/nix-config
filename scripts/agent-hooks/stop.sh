#!/usr/bin/env bash
# The agent client's hook when a turn ends: check what the branch changed.
set -euo pipefail
# shellcheck source=scripts/agent-hooks/lib.sh
. scripts/agent-hooks/lib.sh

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

# The user stopped the agent, so do not restart it. Only Antigravity runs the
# hook then.
[[ $(jq -r '.terminationReason // empty' <<<"$payload") != USER_CANCELED ]] || answer stop

active=$(jq -r '.stop_hook_active // .continuationActive // false' <<<"$payload")
stamp=$(git rev-parse --git-path agent-check-ok)
now=$(fingerprint)
if [[ -f $stamp && $(<"$stamp") == "$now" ]]; then
  answer stop
fi
if scripts/check.sh changed >"$log" 2>&1; then
  printf '%s\n' "$now" >"$stamp"
  answer stop
fi
if [[ $active == true ]]; then
  # One corrective turn only: a missing tool or a failure the agent
  # cannot fix needs the user, not another loop.
  cat "$log" >&2
  [[ $client == claude ]] || answer stop
  printf '{"systemMessage":"The repository checks still fail after the corrective turn. Report the remaining failures to the user."}\n'
  exit 0
fi
answer stop "Repository checks failed. Fix the failures below, rerun \`just check changed\`, and update your report.
$(<"$log")"
