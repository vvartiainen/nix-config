#!/bin/sh

# Make the focused window narrower or wider. The scroll layout ignores window
# resizes and gives every column the same width, so change that width there.

case "${1:-}" in
narrower) sign=- ;;
wider) sign= ;;
*)
  echo "usage: resize.sh narrower|wider [--fine]" >&2
  exit 2
  ;;
esac

if [ "${2:-}" = "--fine" ]; then
  pixels=25 ratio=0.01
else
  pixels=100 ratio=0.05
fi

layout=$(yabai -m query --spaces --space | jq -r '.type')

if [ "$layout" = "scroll" ]; then
  width=$(yabai -m config scroll_column_width)
  # yabai needs a decimal point, which awk takes from the locale. Its own limits
  # are 0.1 and 0.9.
  width=$(LC_ALL=C awk -v width="$width" -v step="$sign$ratio" 'BEGIN {
    width += step
    if (width < 0.1) width = 0.1
    if (width > 0.9) width = 0.9
    printf "%.2f", width
  }')
  yabai -m config scroll_column_width "$width"
else
  yabai -m window --resize "right:$sign$pixels:0" ||
    yabai -m window --resize "left:$sign$pixels:0"
fi
