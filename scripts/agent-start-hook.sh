#!/usr/bin/env bash
# agent-start-hook.sh [antigravity|pi]
# The agent client's hook when a session starts: prepare the worktree, and
# tell the agent only if that fails. Most clients give the agent the hook's
# plain output; the named ones read JSON.
set -euo pipefail

# Claude runs this file before each of the session's shell commands.
if [[ -n ${CLAUDE_ENV_FILE:-} ]]; then
  # shellcheck disable=SC2016 # The session's shell expands its own PATH.
  printf 'export PATH=%q:"$PATH"\n' "$NIX_CONFIG_DEV_TOOLS" >>"$CLAUDE_ENV_FILE"
fi

message=
if ! output=$(just setup 2>&1); then
  message="just setup failed in this worktree. Fix it before running checks:
$output"
fi

case ${1:-} in
antigravity)
  jq -n --arg message "$message" \
    'if $message == "" then {} else {injectSteps: [{systemMessage: {systemMessage: $message}}]} end'
  ;;
# .pi/extensions/agent-start.ts puts the tools on PATH.
pi) jq -n --arg tools "$NIX_CONFIG_DEV_TOOLS" --arg message "$message" '{$tools, $message}' ;;
*) [[ -z $message ]] || printf '%s\n' "$message" ;;
esac
