#!/bin/sh
set -eu

# Vicinae starts under launchd without the interactive shell's PATH.
PATH="$HOME/.local/bin:/etc/profiles/per-user/$(id -un)/bin:/opt/homebrew/bin:$PATH"

# Keep project instructions out of the conversation and pass questions as
# stdin so leading flags and @file references stay literal.
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
cd "$workdir"
provider=$(printf '%s' "${1:-deepseek}" | tr '[:upper:]' '[:lower:]')
case "$provider" in
deepseek)
  pi --print --no-session --no-tools --no-extensions --no-mcp --no-context-files
  ;;
claude)
  claude --print --no-session-persistence --tools "" --strict-mcp-config
  ;;
codex)
  codex exec --ephemeral --skip-git-repo-check --sandbox read-only \
    --disable shell_tool -c 'web_search="disabled"' --color never - 2>diagnostics || {
      status=$?
      cat diagnostics
      exit "$status"
    }
  ;;
*)
  printf 'Choose deepseek, claude or codex.\n'
  exit 2
  ;;
esac
