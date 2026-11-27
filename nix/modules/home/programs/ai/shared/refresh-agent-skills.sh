# shellcheck shell=bash

marketplace=ville-skills
codex=/opt/homebrew/bin/codex
claude=/opt/homebrew/bin/claude

# Use global client settings and keep Git from prompting on the terminal.
cd /
export PATH="$PATH:/usr/bin:/bin"
export GIT_TERMINAL_PROMPT=0 SSH_ASKPASS_REQUIRE=never
exec </dev/null

client() {
  # Client errors may contain the configured remote URL.
  timeout --kill-after=5s 30s "$@" 2>/dev/null
}

refresh_codex() {
  local registered
  registered=$(client "$codex" plugin marketplace list --json |
    jq -r --arg name "$marketplace" \
      'any(.marketplaces[]; .name == $name and .marketplaceSource.sourceType == "git")') || return 1
  [[ $registered == true ]] || return 0

  # Codex also refreshes the cache for installed plugins during upgrade.
  client "$codex" plugin marketplace upgrade "$marketplace" >/dev/null
}

refresh_claude() {
  local registered plugins plugin failed=0
  registered=$(client "$claude" plugin marketplace list --json |
    jq -r --arg name "$marketplace" \
      'any(.[]; .name == $name and (.source == "git" or .source == "github"))') || return 1
  [[ $registered == true ]] || return 0

  client "$claude" plugin marketplace update "$marketplace" >/dev/null || return 1
  plugins=$(client "$claude" plugin list --json |
    jq -r --arg suffix "@$marketplace" \
      '.[] | select(.scope == "user" and (.id | endswith($suffix))) | .id') || return 1

  while IFS= read -r plugin; do
    [[ -n $plugin ]] || continue
    client "$claude" plugin update --scope user "$plugin" >/dev/null || failed=1
  done <<<"$plugins"
  return "$failed"
}

if [[ -x $codex ]] && ! refresh_codex; then
  echo "Warning: Codex could not refresh $marketplace during activation." >&2
fi
if [[ -x $claude ]] && ! refresh_claude; then
  echo "Warning: Claude Code could not refresh $marketplace during activation." >&2
fi
