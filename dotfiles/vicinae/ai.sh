#!/bin/sh
set -eu

# Vicinae starts under launchd without the interactive shell's PATH.
PATH="$HOME/.local/bin:/etc/profiles/per-user/$(id -un)/bin:/opt/homebrew/bin:$PATH"

text=$(cat)
case "$text" in
*[![:space:]]*) ;;
*)
  echo 'Enter a question.' >&2
  exit 2
  ;;
esac

selection=${1:-deepseek}
provider=$(printf '%s' "${selection%%/*}" | tr '[:upper:]' '[:lower:]')
case "$provider" in
deepseek | claude | codex) ;;
*)
  echo 'Choose deepseek, claude or codex.' >&2
  exit 2
  ;;
esac
set --
case "$selection" in
*/*)
  model=${selection#*/}
  if [ "$provider" = deepseek ]; then
    model="deepseek/$model"
  fi
  set -- --model "$model"
  ;;
esac

# Keep project instructions out of the conversation and pass questions as
# stdin so leading flags and @file references stay literal.
workdir=$(mktemp -d "${TMPDIR:-/tmp}/ask-ai.XXXXXX")
trap 'rm -rf "$workdir"' EXIT
cd "$workdir"

case "$provider" in
deepseek)
  printf '%s\n' "$text" | pi --mode json --no-session --no-tools --no-extensions --no-mcp --no-context-files "$@"
  ;;
claude)
  printf '%s\n' "$text" | claude --print --no-session-persistence --tools "" --strict-mcp-config \
    --output-format stream-json --verbose --include-partial-messages "$@"
  ;;
codex)
  printf '%s\n' "$text" | codex exec --ephemeral --skip-git-repo-check --sandbox read-only \
    --disable shell_tool -c 'web_search="disabled"' --color never "$@" - 2>diagnostics || {
      status=$?
      cat diagnostics >&2
      exit "$status"
    }
  ;;
esac
