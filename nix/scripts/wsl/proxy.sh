#!/usr/bin/env bash
# Installs the credential proxy's client token and CA in the guest and
# fetches the stand-in Codex login. Runs as `agent` in the guest; the token
# arrives on stdin, so it never touches the Windows disk. Without one, the
# guest keeps the token it has.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=nix/scripts/wsl/lib.sh
. "$here/lib.sh"

token_file=~/.config/agent-proxy/token
token=$(tr -d '\r\n')
if [ -n "$token" ]; then
  (umask 077 && mkdir -p "$(dirname "$token_file")" && printf '%s\n' "$token" >"$token_file")
fi
[ -r "$token_file" ] || {
  echo "No token: pipe the client token to this command." >&2
  exit 1
}

read -r client proxy < <(proxy_endpoint)

fetch() {
  curl -sS --fail-with-body --noproxy '' -x "http://$proxy" \
    -U "$client:$(cat "$token_file")" "http://agent-proxy.internal/$1"
}

# The proxy serves its own CA over the same plain HTTP hop as everything
# else, so compare this fingerprint with the proxy host's.
ca=$(mktemp)
trap 'rm -f "$ca"' EXIT
fetch ca.pem >"$ca"
openssl x509 -in "$ca" -noout -fingerprint -sha256
sudo install -m 0644 "$ca" /usr/local/share/ca-certificates/agent-proxy.crt
sudo update-ca-certificates >/dev/null

identity=$(fetch whoami)
case "$identity" in
*'"codex"'*)
  # Stand-in tokens; the proxy holds and refreshes the real ChatGPT login.
  (umask 077 && mkdir -p ~/.codex && fetch codex/auth.json >~/.codex/auth.json)
  ;;
esac
printf '%s\n' "$identity"
