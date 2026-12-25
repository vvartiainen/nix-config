#!/usr/bin/env bash
# The agent client's hook after it edits files: format them in place, then
# lint them.
set -euo pipefail
# shellcheck source=scripts/agent-hooks/lib.sh
. scripts/agent-hooks/lib.sh

root=$(git rev-parse --show-toplevel)
cd "$root"
export NO_COLOR=1

# A tool names one path, or lists its files in the headers of a patch.
edited=$(jq -r '
  (.tool_input // .toolCall.args // .toolArgs // {})
  | if type == "string" then (fromjson? // {patchText: .}) else . end
  | (.file_path // .path // .Path // empty),
    ((.patchText // .command // "") | split("\n")[]
      | capture("^\\*\\*\\* (Add File|Update File|Move to): (?<path>.+)$").path)
' <<<"$payload")
cwd=$(jq -r '.cwd // empty' <<<"$payload")

files=()
while IFS= read -r f; do
  [[ $f == /* ]] || f=${cwd:-$root}/$f
  [[ -f $f ]] || continue
  f=$(realpath "$f")
  [[ $f != "$root"/* ]] || files+=("${f#"$root"/}")
done <<<"$edited"
((${#files[@]})) || answer edit

status=0
output=$({ treefmt --quiet "${files[@]}" && scripts/lint.sh "${files[@]}"; } 2>&1) || status=1
((! status)) || answer edit "Checks failed for ${files[*]}. Fix the problems below; formatting was already applied.
$output"
answer edit
