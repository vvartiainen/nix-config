# shellcheck shell=bash
# Claude Code and Codex install a declared plugin only through their CLI.
# A failure warns instead of failing the activation.
set -uo pipefail

claude=$1
codex=$2
marketplace=$3
plugin=$4

# A client that asks for input would hang the activation.
exec </dev/null

warn() {
  printf 'Warning: %s\n' "$*" >&2
}

install_claude() {
  local status=0
  "$claude" plugin marketplace add "$marketplace" >/dev/null 2>&1 || status=$?
  if ((status != 0)); then
    warn "Claude Code could not record the marketplace at $marketplace (exit $status); run \"claude plugin marketplace add $marketplace\" by hand."
    return
  fi
  status=0
  "$claude" plugin install "$plugin" >/dev/null 2>&1 || status=$?
  if ((status != 0)); then
    warn "Claude Code could not install $plugin (exit $status); run \"claude plugin install $plugin\" by hand."
  fi
}

install_codex() {
  local status=0
  "$codex" plugin add "$plugin" >/dev/null 2>&1 || status=$?
  if ((status != 0)); then
    warn "Codex could not install $plugin (exit $status); run \"codex plugin add $plugin\" by hand."
  fi
}

if [[ -x $claude ]]; then
  install_claude
else
  warn "$claude is missing, so Claude Code has no marketplace or plugin from this configuration."
fi

if [[ -x $codex ]]; then
  install_codex
else
  warn "$codex is missing, so Codex has no plugin from this configuration."
fi

exit 0
