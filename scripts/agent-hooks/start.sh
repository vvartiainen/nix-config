#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/agent-hooks/lib.sh
. scripts/agent-hooks/lib.sh

if [[ -n ${CLAUDE_ENV_FILE:-} ]]; then
  # shellcheck disable=SC2016
  printf 'export PATH=%q:"$PATH"\n' "$NIX_CONFIG_DEV_TOOLS" >>"$CLAUDE_ENV_FILE"
fi

output=$(just setup 2>&1) ||
  answer start "just setup failed in this worktree. Fix it before running checks:
$output"
answer start
