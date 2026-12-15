#!/bin/sh
# @vicinae.schemaVersion 1
# @vicinae.title Open Clipboard Directory in Kitty
# @vicinae.mode compact
# @vicinae.icon 🐱
# @vicinae.description Open a new Kitty window at the copied directory path
# @vicinae.keywords ["terminal", "folder", "worktree", "path"]

set -eu

directory=$(pbpaste)
case "$directory" in
\~/*) directory="$HOME/${directory#\~/}" ;;
esac
if [ "${directory#/}" != "$directory" ] && [ -d "$directory" ]; then
  exec open -na kitty --args --directory "$directory"
fi
printf 'Copy an existing directory path starting with / or ~/ first.\n'
exit 1
