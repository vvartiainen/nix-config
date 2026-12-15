#!/bin/bash
# @vicinae.schemaVersion 1
# @vicinae.title Open T3 Worktree in Kitty
# @vicinae.mode compact
# @vicinae.icon 🐱
# @vicinae.description Choose a local T3 Code worktree by project and branch
# @vicinae.keywords ["terminal", "t3 code", "branch", "project"]

set -eu

root="$HOME/.t3/worktrees"
paths=()
labels=()
for path in "$root"/*/*; do
  [[ -d "$path" ]] || continue
  relative=${path#"$root"/}
  label=$relative
  if [[ -e "$path/.git" ]] && branch=$(git -C "$path" symbolic-ref --quiet --short HEAD); then
    label="${relative%%/*}  —  $branch  (${path##*/})"
  fi
  paths+=("$path")
  labels+=("$label")
done

if [[ ${#paths[@]} -eq 0 ]]; then
  echo 'No local T3 worktrees found.'
  exit 1
fi

selection=$(osascript - "${labels[@]}" <<'APPLESCRIPT'
on run labels
  set picked to choose from list labels with title "Open in Kitty" with prompt "Choose a T3 worktree"
  if picked is false then return ""
  return item 1 of picked
end run
APPLESCRIPT
)
[[ -n "$selection" ]] || exit 0
for index in "${!labels[@]}"; do
  if [[ ${labels[index]} == "$selection" ]]; then
    exec open -na kitty --args --directory "${paths[index]}"
  fi
done
echo 'The selected worktree could not be found.'
exit 1
