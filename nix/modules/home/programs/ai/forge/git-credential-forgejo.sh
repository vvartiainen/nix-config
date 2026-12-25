# shellcheck shell=bash
set -eu

keystore=${FORGE_KEYSTORE:-}
operation=${1:-get}
# Lookups only: store and erase would let a sandboxed process rewrite the token file.
case $operation in
get) ;;
store | erase) exit 0 ;;
*)
  echo "usage: git-credential-forgejo get|store|erase" >&2
  exit 2
  ;;
esac
[ -n "$keystore" ] && [ -f "$keystore" ] || exit 0
host=$(awk '/^host=/ { sub(/^host=/, ""); print; exit }')
[ -n "$host" ] || exit 0
token=$(jq -r --arg host "$host" '.hosts[$host].token // empty' "$keystore" 2>/dev/null) || exit 0
[ -n "$token" ] || exit 0
# Forgejo accepts any user name with an application token.
printf 'username=forge-token\npassword=%s\n' "$token"
