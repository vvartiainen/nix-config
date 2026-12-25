#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh

(($#)) || set -- "${parts[@]}"
for target; do
  case $target in
  config)
    if need python3 node; then
      run python3 -B scripts/behavior-tests.py
    fi
    ;;
  repo) run scripts/test-hooks.sh ;;
  *) usage "just test [config|repo]..." ;;
  esac
done
exit "$failed"
