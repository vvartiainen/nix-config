#!/usr/bin/env bash
# The agent client's hook when a session starts: prepare the worktree. Clients
# give the agent what this prints, so it is silent unless the setup fails.
set -euo pipefail

# Claude runs this file before each of the session's shell commands. Other
# clients have no equivalent, so AGENTS.md points them to dev-shell.sh.
if [[ -n ${CLAUDE_ENV_FILE:-} ]]; then
  # shellcheck disable=SC2016 # The session's shell expands its own PATH.
  printf 'export PATH=%q:"$PATH"\n' "$NIX_CONFIG_DEV_TOOLS" >>"$CLAUDE_ENV_FILE"
fi

if ! output=$(just setup 2>&1); then
  printf 'just setup failed in this worktree. Fix it before running checks:\n%s\n' "$output"
fi
