# shellcheck shell=bash
# Scan Atuin and zsh history for secrets with gitleaks, and optionally delete
# the entries that contain them. Secrets are never printed.

usage() {
  cat <<'EOF'
Usage: atuin-secrets [--delete]

Scan Atuin history and ~/.zsh_history for secrets with gitleaks and list
the findings with the secret redacted.

  --delete  Delete the matching Atuin entries (synced as deletions) and
            remove the matching lines from ~/.zsh_history, after confirming.
EOF
}

delete=false
case "${1:-}" in
  "") ;;
  --delete) delete=true ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/atuin-secrets.XXXXXX")
staged=""
trap 'rm -rf "$work"; [ -z "$staged" ] || rm -f "$staged"' EXIT
mkdir "$work/scan"

# Rewrite the file a symlinked history points to, instead of replacing the
# link with a regular file and leaving the real history untouched.
history_file="$HOME/.zsh_history"
if [ -f "$history_file" ]; then
  history_file=$(realpath "$history_file")
fi

atuin history list --cmd-only >"$work/scan/atuin"
if [ -f "$history_file" ]; then
  cp "$history_file" "$work/scan/zsh"
fi

gitleaks dir "$work/scan" --no-banner --log-level error --exit-code 0 \
  --report-format json --report-path "$work/report.json"

count=$(jq length "$work/report.json")
if [ "$count" -eq 0 ]; then
  echo "No secrets found."
  exit 0
fi

jq -r '.[] | [
    "\(.File | split("/") | last):\(.StartLine)",
    .RuleID,
    (.Secret as $secret | .Match | split($secret) | join("****") | .[0:120])
  ] | join("  ")' "$work/report.json"
echo
echo "$count finding(s)."

if [ "$delete" = false ]; then
  echo "Run 'atuin-secrets --delete' to delete them; review false positives first."
  exit 0
fi

# An empty pattern in 'grep -f' matches every line, so never carry one over.
jq -r '.[].Secret | select(length > 0)' "$work/report.json" | sort -u >"$work/secrets"

# Only delete a secret from Atuin when every command the search matches
# really contains it, since full-text search treats some characters as
# operators.
: >"$work/atuin-secrets"
atuin_entries=0
while IFS= read -r secret; do
  [ -n "$secret" ] || continue
  matched=0
  exact=true
  while IFS= read -r -d '' command; do
    matched=$((matched + 1))
    if [[ $command != *"$secret"* ]]; then
      exact=false
    fi
  done < <(atuin search --filter-mode global --search-mode fulltext \
    --include-duplicates --cmd-only --print0 -- "$secret")
  if [ "$matched" -eq 0 ]; then
    continue
  fi
  if [ "$exact" = false ]; then
    echo "Skipping a secret whose search also matches other commands;" \
      "delete it with 'atuin search -i'." >&2
    continue
  fi
  printf '%s\n' "$secret" >>"$work/atuin-secrets"
  atuin_entries=$((atuin_entries + matched))
done <"$work/secrets"

# grep exits 1 when no line matches, which is a valid result. Anything else
# means the history could not be read, so nothing is deleted.
zsh_lines=0
if [ -f "$history_file" ]; then
  status=0
  zsh_lines=$(LC_ALL=C grep -c -F -f "$work/secrets" "$history_file") || status=$?
  case "$status" in
    0 | 1) zsh_lines=${zsh_lines:-0} ;;
    *)
      echo "Could not read $history_file (grep exit $status); nothing deleted." >&2
      exit 1
      ;;
  esac
fi

echo "This deletes $atuin_entries Atuin entries and $zsh_lines ~/.zsh_history lines."
printf 'Continue? [y/N] '
read -r answer || answer=""
case "$answer" in
  y | Y) ;;
  *)
    echo "Nothing deleted."
    exit 0
    ;;
esac

if [ "$zsh_lines" -gt 0 ]; then
  # Filter into a file next to the history, so the replacement is one rename.
  # It starts as a copy of the history, which keeps the mode, owner and ACLs.
  # A failed or interrupted filter leaves the old history untouched.
  staged=$(mktemp "${history_file%/*}/.zsh_history.XXXXXX")
  cp -p "$history_file" "$staged"
  exec 3>"$staged"
  status=0
  LC_ALL=C grep -v -F -f "$work/secrets" "$history_file" >&3 || status=$?
  exec 3>&-
  case "$status" in
    0 | 1) ;;
    *)
      echo "Could not filter $history_file (grep exit $status); nothing deleted." >&2
      exit 1
      ;;
  esac
  mv "$staged" "$history_file"
  staged=""
fi

while IFS= read -r secret; do
  atuin search --filter-mode global --search-mode fulltext --delete -- "$secret"
done <"$work/atuin-secrets"

echo "Done. Restart open shells so they don't write old history back, and"
echo "run 'atuin-secrets' again to check."
