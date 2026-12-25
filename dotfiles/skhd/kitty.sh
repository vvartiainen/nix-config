#!/bin/bash

[ "${1:-}" = action ] || exit 1
shift

# yabai may not manage the quick access app, so prefer the frontmost pid.
window=$(/opt/yabai/bin/yabai -m query --windows --window 2>/dev/null)
window_pid=$(jq -r '.pid // empty' <<<"$window" 2>/dev/null)
front_pid=$(lsappinfo info -only pid "$(lsappinfo front)" 2>/dev/null | grep -o '[0-9][0-9]*' | head -n 1)

# listen_on in kitty.conf creates one socket per Kitty process.
socket="$HOME/.local/state/kitty/rc-${front_pid:-$window_pid}"
[ -S "$socket" ] || exit 1
exec kitten @ --to "unix:$socket" action "$@"
