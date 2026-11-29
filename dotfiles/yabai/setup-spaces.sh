#!/bin/sh

# Space indexes shift when a display is added or removed, so label by index
# only while a label is missing, and place Spaces by label.
setup_space() {
  spaces=$(yabai -m query --spaces) || return 0
  if ! printf '%s' "$spaces" | jq -e --arg label "$2" 'any(.label == $label)' >/dev/null; then
    yabai -m query --spaces --space "$1" >/dev/null 2>&1 || return 0
    yabai -m space "$1" --label "$2"
  fi
  space=$(yabai -m query --spaces --space "$2") || return 0
  if yabai -m query --displays --display "$3" >/dev/null 2>&1 &&
    [ "$(printf '%s' "$space" | jq -r '.display')" != "$3" ]; then
    yabai -m space "$2" --display "$3"
  fi
}

setup_space 1 Start 1
setup_space 2 Browser 2
setup_space 3 Code 2
setup_space 4 Misc 2
setup_space 5 Notes 2
setup_space 6 Mail 2
