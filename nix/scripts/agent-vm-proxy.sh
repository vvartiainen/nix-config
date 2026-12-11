#!/usr/bin/env bash
# Grants the VM proxy services and installs its token and CA.
set -euo pipefail

services=${1:?usage: agent-vm-proxy.sh SERVICE[,SERVICE...]}
client=agent-vm

agent-proxy client add "$client" --services "$services" --mode open >/dev/null

# A new token would cut off processes that started with the current one,
# such as T3 Code's server, so keep a token that still works. A new one goes
# to the guest without touching this Mac's disk; stderr repeats it in a usage
# hint, so drop that.
if ! ssh "$client" bash -s 2>/dev/null <<'GUEST'
curl -fsS -o /dev/null -x http://127.0.0.1:3128 \
  -U "agent-vm:$(cat ~/.config/agent-proxy/token)" \
  http://agent-proxy.internal/whoami
GUEST
then
  agent-proxy client token "$client" 2>/dev/null |
    ssh "$client" 'umask 077
      mkdir -p ~/.config/agent-proxy
      cat >~/.config/agent-proxy/token'
fi

agent-proxy ca export |
  ssh "$client" 'sudo tee /usr/local/share/ca-certificates/agent-proxy.crt >/dev/null
    sudo update-ca-certificates >/dev/null'

ssh "$client" bash -s -- "$services" <<'GUEST'
set -euo pipefail
fetch() {
  curl -sS --fail-with-body -x http://127.0.0.1:3128 \
    -U "agent-vm:$(cat ~/.config/agent-proxy/token)" \
    "http://agent-proxy.internal/$1"
}
case ",$1," in
*,codex,*)
  # Stand-in tokens; the proxy holds and refreshes the real ChatGPT login.
  (umask 077 && mkdir -p ~/.codex && fetch codex/auth.json >~/.codex/auth.json)
  ;;
esac
fetch whoami
echo
GUEST
