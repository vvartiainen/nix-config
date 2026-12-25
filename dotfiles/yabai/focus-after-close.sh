#!/bin/sh

yabai -m query --windows --window >/dev/null 2>&1 && exit 0

space=$(yabai -m query --spaces --space | jq -r '.index')
recent=$(yabai -m query --windows --window recent 2>/dev/null | jq -r '.space // empty')
if [ "$recent" = "$space" ]; then
  yabai -m window --focus recent
else
  yabai -m window --focus first
fi
