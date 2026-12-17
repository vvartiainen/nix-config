#!/usr/bin/env bash
# Probes the fence from inside the guest. Each argument is
# WANT|LABEL|HOST|PORT, where WANT is `blocked`, `reachable` or `info`.
set -uo pipefail

failed=0
for probe in "$@"; do
  IFS='|' read -r want label host port <<<"$probe"
  got=blocked
  if timeout 4 bash -c "</dev/tcp/$host/$port" 2>/dev/null; then
    got=reachable
  fi
  printf '%-9s %-26s %s:%s\n' "$got" "$label" "$host" "$port"
  # `info` probes are reported without a verdict.
  [ "$want" = info ] || [ "$got" = "$want" ] || failed=1
done

if getent hosts example.com >/dev/null; then
  echo "resolves  example.com"
else
  echo "DNS does not work in the guest." >&2
  failed=1
fi

# wsl.conf turns both off. Root in the guest could turn them back on: the
# interop handler is registered for the whole WSL VM and only declines to
# serve this distribution.
if grep -qx 'enabled=false' /etc/wsl.conf && [ -z "${WSL_INTEROP:-}" ]; then
  echo "off       Windows interop"
else
  echo "enabled   Windows interop (expected off)"
  failed=1
fi
if grep -qE 'aname=drvfs| drvfs ' /proc/mounts; then
  echo "mounted   Windows drives (expected none)"
  failed=1
else
  echo "none      Windows drive mounts"
fi

exit "$failed"
