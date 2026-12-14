#!/usr/bin/env bash
# The agent client's hook after it edits a file: format the file in place,
# then lint it. Reads the client's JSON on stdin. Exit 2 sends stderr back to
# the agent.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
export NO_COLOR=1

f=$(jq -r '.tool_input.file_path // .tool_input.path // empty')
[[ -n $f && -f $f ]] || exit 0
f=$(realpath "$f")
[[ $f == "$root"/* ]] || exit 0
f=${f#"$root"/}

status=0
treefmt --quiet "$f" >&2 || status=1
scripts/lint.sh "$f" || status=1
if ((status)); then
  echo "Checks failed for $f. Fix the problems above; formatting was already applied." >&2
  exit 2
fi
