#!/bin/sh

app_icons() {
  # Rebuild the arguments in order so the font's mapper still runs once.
  for app_name do
    shift
    case "$app_name" in
    "T3 Code (Beta)") set -- "$@" "T3 Code" ;;
    *) set -- "$@" "$app_name" ;;
    esac
  done

  icon_map.sh "$@"
}
