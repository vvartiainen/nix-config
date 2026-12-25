#!/usr/bin/env bash
# The agent client's hook when a session starts: prepare the worktree, and
# tell the agent only if that fails.
set -euo pipefail
# shellcheck source=scripts/agent-hooks/lib.sh
. scripts/agent-hooks/lib.sh

# Claude runs this file before each of the session's shell commands. Extensions
# for Pi and OpenCode run `just agent-tools` instead.
if [[ -n ${CLAUDE_ENV_FILE:-} ]]; then
  # shellcheck disable=SC2016 # The session's shell expands its own PATH.
  printf 'export PATH=%q:"$PATH"\n' "$NIX_CONFIG_DEV_TOOLS" >>"$CLAUDE_ENV_FILE"
fi

output=$(just setup 2>&1) ||
  answer start "just setup failed in this worktree. Fix it before running checks:
$output"
answer start
