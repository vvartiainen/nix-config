# shellcheck shell=bash
# Run a read-only Rex command against the local server. Agent policies let
# this wrapper reach Rex's socket without a prompt, so it accepts only
# commands that list, inspect, capture or wait, and refuses anything that
# could type into a terminal, change a layout, start a server or pick
# another server or client. Use plain `rex` for everything else; it asks.
#
#   rex-read ls|whoami|capture|wait [ARGS...]
#   rex-read client ls|window ls|block ls|block inspect|session inspect [ARGS...]
#   rex-read block call [-b BLOCK] [-s SESSION] [-w WINDOW] process|modes
#   rex-read --help|--version|version

die() {
  echo "rex-read: $*; use rex for other commands" >&2
  exit 2
}

[ $# -gt 0 ] || die "no command"

# These select another server, client, config or socket directory. Keep
# REX_BLOCK and REX_SESSION, which only pick the default target.
unset REX_SERVER REX_CLIENT REX_AUTOSTART REX_CONFIG REX_HOME REX_RUNTIME_DIR

# Another server would be reached over SSH with caller-chosen options, and
# -C sends the command to a GUI client. Combined short flags count as well.
for arg in "$@"; do
  case $arg in
    --) die "-- is not accepted" ;;
    --server* | --client* | --autostart*) die "$arg is not accepted" ;;
    --*) ;;
    -*[SC]*) die "$arg is not accepted" ;;
  esac
done

case $1 in
  --help | -h | --version | version)
    [ $# -eq 1 ] || die "unexpected arguments"
    exec rex "$1"
    ;;
  ls | list | whoami | capture | wait) words=1 ;;
  client | window | session | block)
    case "$1 ${2:-}" in
      "client ls" | "client list" | "window ls" | "window list" | "block ls" | "block list" | \
        "block inspect" | "session inspect") words=2 ;;
      "block call")
        # Only `process` and `modes` are read-only; other methods, such as
        # `write`, act on the terminal. Find the method between the flags.
        method=() rest=("${@:3}")
        i=0
        while [ $i -lt ${#rest[@]} ]; do
          case ${rest[$i]} in
            -b | -s | -w | --block | --session | --window) i=$((i + 2)) ;;
            -[bsw]?* | --block=* | --session=* | --window=*) i=$((i + 1)) ;;
            -*) die "${rest[$i]} is not accepted by block call" ;;
            *) method+=("${rest[$i]}"); i=$((i + 1)) ;;
          esac
        done
        [ ${#method[@]} -eq 1 ] || die "block call takes one method and no arguments"
        case ${method[0]} in
          process | modes) words=2 ;;
          *) die "block call ${method[0]} is not read-only" ;;
        esac
        ;;
      *) die "$1 ${2:-} is not read-only" ;;
    esac
    ;;
  *) die "$1 is not read-only" ;;
esac

# Never start a missing server outside the agent sandbox.
exec rex "${@:1:words}" --autostart=false "${@:words+1}"
