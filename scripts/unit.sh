#!/usr/bin/env bash
# unit.sh [config|repo]...
# The unit tests: offline, with synthetic data and no running applications.
# See lib.sh for targets.
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh

(($#)) || set -- "${parts[@]}"
for target; do
  case $target in
  # The fast behavior suites under tests/; `just integration` adds the
  # schema, policy and Kitty runtime suites.
  config)
    if need python3 node; then
      run python3 -B scripts/behavior-tests.py
    fi
    ;;
  # The Git and agent hooks, in a disposable checkout.
  repo) run tests/repository/test-hooks.sh ;;
  *) usage "just test [config|repo]..." ;;
  esac
done
exit "$failed"
