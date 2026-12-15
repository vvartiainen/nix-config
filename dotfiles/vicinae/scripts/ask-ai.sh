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

case ${1-} in
*[![:space:]]*) ;;
*)
  printf 'Enter a question.\n'
  exit 2
  ;;
esac

printf '%s\n' "$1" | /bin/sh "$HOME/.local/libexec/vicinae-ai.sh" "${2-}"
