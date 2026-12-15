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

claude_warning() {
  printf 'Warning: failed to %s while refreshing %s for Claude Code during activation (exit %s).\n' \
    "$1" "$marketplace" "$2" >&2
}

refresh_claude() {
  local registered plugins plugin
  registered=$(client "$claude" plugin marketplace list --json |
    jq -r --arg name "$marketplace" \
      'any(.[]; .name == $name and (.source == "git" or .source == "github"))' 2>/dev/null) ||
    {
      claude_warning "list marketplaces" "$?"; return
    }
  [[ $registered == true ]] || return 0

  # Claude Code applies its settings' env, which points Git at the agents'
  # Forgejo login. Pull its checkout with the user's own login instead.
  client git -C "$CLAUDE_CONFIG_DIR/plugins/marketplaces/$marketplace" pull --ff-only --quiet ||
    {
      claude_warning "pull the marketplace checkout" "$?"; return
    }
  plugins=$(client "$claude" plugin list --json |
    jq -r --arg suffix "@$marketplace" \
      '.[] | select(.scope == "user" and (.id | endswith($suffix))) | .id' 2>/dev/null) ||
    {
      claude_warning "list installed plugins" "$?"; return
    }

  while IFS= read -r plugin; do
    [[ -n $plugin ]] || continue
    client "$claude" plugin update --scope user "$plugin" >/dev/null ||
      claude_warning "update a user plugin" "$?"
  done <<<"$plugins"
}

if [[ -x $claude ]]; then
  refresh_claude
fi
if [[ -x $codex ]] && ! refresh_codex; then
  echo "Warning: Codex could not refresh $marketplace during activation." >&2
fi
