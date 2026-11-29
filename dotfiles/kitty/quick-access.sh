#!/bin/sh
# Usage: quick-access.sh [kitten quick-access-terminal options and command]
#
# The first time Kitty hides a freshly started quick access panel, it keeps
# keyboard focus with no window on screen. Hiding the whole app, like Cmd+H,
# makes macOS return focus to the previous app. macOS refuses to hide the
# accessory app from outside, so ask Kitty through its remote control socket.
# The metrics view disables that socket and keeps Kitty's default behavior.

group=quick-access
previous=
for arg in "$@"; do
  case "$arg" in
    --instance-group=*) group=${arg#*=} ;;
    *) [ "$previous" = --instance-group ] && group=$arg ;;
  esac
  previous=$arg
done

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
pid=$(pgrep -f -- "kitty-quick-access .*--instance-group=$group( |\$)" | head -n 1)
visible=0
if [ -n "$pid" ]; then
  visible=$(/usr/bin/osascript -l JavaScript "$script_dir/quick-access.js" visible "$pid")
fi

kitten quick-access-terminal "$@" || exit
socket="$HOME/.local/state/kitty/rc-$pid"
if [ "$visible" = 1 ] && [ -S "$socket" ]; then
  /usr/bin/osascript -l JavaScript "$script_dir/quick-access.js" wait-hidden "$pid"
  kitten @ --to "unix:$socket" action hide_macos_app
fi
