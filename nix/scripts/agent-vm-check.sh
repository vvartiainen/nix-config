#!/usr/bin/env bash
# Checks that the VM cannot reach this Mac or private networks. Serves a
# throwaway page on every interface of this Mac while it runs.
set -uo pipefail

port=18081
python3 -m http.server "$port" --bind 0.0.0.0 >/dev/null 2>&1 &
listener=$!
trap 'kill "$listener" 2>/dev/null' EXIT
sleep 1

failed=0
# Without this, a listener that never started would read as blocked.
if ! curl -s -o /dev/null -m 2 "http://127.0.0.1:$port/"; then
  echo "The test page did not start on this Mac." >&2
  exit 1
fi
expect() {
  local want=$1 label=$2 url=$3 got=blocked
  if ssh agent-vm curl -s -o /dev/null -m 5 --noproxy "'*'" "$(printf '%q' "$url")"; then
    got=reachable
  fi
  printf '%-9s %-22s %s\n' "$got" "$label" "$url"
  [ "$got" = "$want" ] || failed=1
}

expect blocked "Mac loopback" "http://192.168.5.2:$port/"
for interface in $(ifconfig -l); do
  address=$(ipconfig getifaddr "$interface" 2>/dev/null) || continue
  expect blocked "Mac $interface" "http://$address:$port/"
done
while read -r address; do
  expect blocked "Mac tailnet" "http://$address:$port/"
done < <(ifconfig | awk '/inet 100\./ {print $2}')
if ssh agent-vm getent hosts example.com >/dev/null; then
  echo "resolves  example.com"
else
  echo "DNS does not work in the VM." >&2
  failed=1
fi
expect reachable "public internet" "https://example.com/"

# Ports the guest binds must not appear on this Mac's loopback.
ssh agent-vm bash -s <<'GUEST' &
timeout 12 python3 -m http.server 18082 --bind 0.0.0.0 >/dev/null 2>&1 &
timeout 12 python3 -m http.server 18083 --bind 127.0.0.1 >/dev/null 2>&1 &
timeout 12 python3 -m http.server 18084 --bind :: >/dev/null 2>&1 &
wait
GUEST
guest=$!
sleep 8
for guest_port in 18082 18083 18084; do
  got=closed
  if curl -s -o /dev/null -m 2 "http://127.0.0.1:$guest_port/"; then
    got=open
    failed=1
  fi
  printf '%-9s %-22s %s\n' "$got" "guest port on this Mac" "$guest_port"
done
wait "$guest"

if [ "$failed" -ne 0 ]; then
  echo "The agent VM fence is not holding; see docs/agents/agent-vm.md." >&2
  exit 1
fi
