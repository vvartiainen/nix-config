#!/bin/sh
# @vicinae.schemaVersion 1
# @vicinae.title Ask AI
# @vicinae.mode fullOutput
# @vicinae.icon 💬
# @vicinae.description Ask DeepSeek, Claude or Codex a one-off question
# @vicinae.keywords ["deepseek", "claude", "codex"]
# @vicinae.argument1 {"type":"text","placeholder":"Question"}
# @vicinae.argument2 {"type":"text","placeholder":"deepseek (default), claude or codex","optional":true}

set -eu

# Vicinae starts under launchd without the interactive shell's PATH.
PATH="$HOME/.local/bin:/etc/profiles/per-user/$(id -un)/bin:/opt/homebrew/bin:$PATH"

case ${1-} in
*[![:space:]]*) ;;
*)
  printf 'Enter a question.\n'
  exit 2
  ;;
esac

# Keep project instructions out of the conversation and pass questions as
# stdin so leading flags and @file references stay literal.
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
cd "$workdir"
provider=$(printf '%s' "${2:-deepseek}" | tr '[:upper:]' '[:lower:]')
case "$provider" in
deepseek)
  printf '%s\n' "$1" | pi --print --no-session --no-tools --no-extensions --no-mcp --no-context-files
  ;;
claude)
  printf '%s\n' "$1" | claude --print --no-session-persistence --tools "" --strict-mcp-config
  ;;
codex)
  printf '%s\n' "$1" | codex exec --ephemeral --skip-git-repo-check --sandbox read-only \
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
