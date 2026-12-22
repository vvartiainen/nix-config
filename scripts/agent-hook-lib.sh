# shellcheck shell=bash
# Sourced by the agent-*-hook.sh scripts. .claude/settings.json declares the
# hooks. Copilot reads that file itself, and `convert-claude-hooks` generates
# the other clients' files from it. The clients send and accept different JSON,
# which is handled here.

payload='{}'
[[ -t 0 ]] || payload=$(cat)
payload=${payload:-'{}'}

# Pi, OpenCode and Codex hooks follow Claude's conventions.
client=claude
if [[ -n ${COPILOT_PROJECT_DIR:-} ]]; then
  client=copilot
elif jq -e 'has("conversationId")' <<<"$payload" >/dev/null 2>&1; then
  client=antigravity
fi

# answer start|edit|stop [MESSAGE]
# End the hook, giving the agent the message. A message from the Stop hook
# also makes the agent continue. Start with what to do, since some clients cut
# long messages.
# shellcheck disable=SC2016 # jq expands $message.
answer() {
  local filter='{}'
  case $client:$1:${2:+message} in
  copilot:stop:message) filter='{decision: "block", reason: $message}' ;;
  copilot:*:message) filter='{additionalContext: $message}' ;;
  antigravity:start:message) filter='{injectSteps: [{systemMessage: {systemMessage: $message}}]}' ;;
  # This replaces the tool's own result, so repeat it.
  antigravity:edit:message) filter='{overwriteResult: "\(.result // "")\n\n\($message)"}' ;;
  antigravity:stop:message) filter='{decision: "continue", reason: $message}' ;;
  claude:start:message)
    printf '%s\n' "$2"
    exit 0
    ;;
  claude:*:message)
    printf '%s\n' "$2" >&2
    exit 2
    ;;
  claude:start: | claude:edit:) exit 0 ;;
  esac
  jq --arg message "${2:-}" "$filter" <<<"$payload"
  exit 0
}
