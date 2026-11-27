#!/bin/bash

# Called with a mode by skhd, or without arguments to report the active mode.
state_dir="${XDG_CACHE_HOME:-$HOME/.cache}/skhd"
state_file="$state_dir/mode"
pid_file="/tmp/skhd_${USER}.pid"
daemon_pid=
if [ -r "$pid_file" ]; then
  read -r daemon_pid < "$pid_file"
fi

if [ "$#" -gt 0 ]; then
  case "$1" in
    default) rm -f "$state_file" ;;
    window|resize|herdr|kitty|zen|rex)
      # skhd writes its PID before loading the configuration.
      case "$daemon_pid" in
        ''|*[!0-9]*) exit 0 ;;
      esac
      mkdir -p "$state_dir"
      temporary=$(mktemp "$state_dir/.mode.XXXXXX") || exit 1
      printf '%s %s\n' "$1" "$daemon_pid" > "$temporary"
      mv -f "$temporary" "$state_file"
      ;;
    *) exit 1 ;;
  esac
  sketchybar --trigger skhd_mode >/dev/null 2>&1 || true
  exit 0
fi

mode=default
owner=
if [ -r "$state_file" ]; then
  read -r mode owner < "$state_file"
fi
case "$owner" in
  ''|*[!0-9]*) mode=default ;;
  *)
    if [ "$owner" != "$daemon_pid" ] || ! kill -0 "$owner" 2>/dev/null; then
      mode=default
    fi
    ;;
esac

# App-specific capture follows its app. Events provide the app immediately;
# polling also recovers if the bar restarted or missed an app-switch event.
if [ "$mode" = herdr ] || [ "$mode" = kitty ] || [ "$mode" = zen ] || [ "$mode" = rex ]; then
  if [ "${SENDER:-}" = front_app_switched ]; then
    front_app="${INFO:-}"
  else
    front_app=$(lsappinfo info "$(lsappinfo front)" 2>/dev/null | sed -n '1s/^"\(.*\)" ASN:.*/\1/p')
  fi
  in_app=
  case "$mode:$front_app" in
    *:|herdr:kitty|herdr:Kitty|kitty:kitty|kitty:Kitty|kitty:kitty-quick-access|zen:zen|zen:Zen|zen:'Zen Browser'|zen:'Zen Browser (Beta)'|rex:Rex|rex:'Rex Beta') in_app=1 ;;
  esac
  # Herdr prefixes the Kitty title with "herdr · " (window_title in
  # herdr.nix), including remote sessions. An unknown title keeps the mode.
  if [ -n "$in_app" ] && [ "$mode" = herdr ]; then
    title=$(/opt/yabai/bin/yabai -m query --windows --window 2>/dev/null | jq -r '.title // empty')
    case "$title" in
      ''|'herdr · '*) ;;
      *) in_app= ;;
    esac
  fi
  # A reload returns skhd to default; its native callback clears the state.
  if [ -z "$in_app" ] && /opt/skhd/bin/skhd --reload >/dev/null 2>&1; then
    mode=default
  fi
fi

printf '%s\n' "$mode"
