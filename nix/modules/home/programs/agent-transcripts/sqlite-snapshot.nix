# Copy live SQLite session stores, such as OpenCode's opencode.db, into the
# transcript archive. The Mac archive job and the agent VM both run it, so
# the VM needs no sqlite3 of its own on PATH.
{ pkgs }:
pkgs.writeShellApplication {
  name = "agent-transcripts-sqlite-snapshot";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.diffutils
    pkgs.sqlite
  ];
  text = ''
    if [ "$#" -ne 3 ]; then
      echo "Usage: agent-transcripts-sqlite-snapshot SOURCE_DIR PATTERN DEST_DIR" >&2
      exit 2
    fi
    [ -d "$1" ] || exit 0
    src_dir=$(realpath "$1") pattern=$2 dest_dir=$3
    umask 077
    shopt -s nullglob

    # $1 is the source database, $2 its snapshot.
    snapshot() {
      # Skip a store unchanged since its snapshot, counting its WAL.
      if [ -f "$2" ] && [ ! "$1" -nt "$2" ] && [ ! "$1-wal" -nt "$2" ]; then
        return 0
      fi
      mkdir -p "$dest_dir"
      # Hidden, so an upload running meanwhile skips it.
      tmp=$(mktemp "$dest_dir/.$(basename "$2").XXXXXX")
      # The backup API gives a consistent copy while the agent writes. The
      # copy leaves WAL mode, because AgentsView opens stores read-only in a
      # directory it cannot write, where it cannot read a WAL database.
      # sqlite3 takes the target from a dot command, so pass a bare name.
      if ! (cd "$dest_dir" && sqlite3 -cmd ".timeout 5000" "$1" ".backup $(basename "$tmp")") ||
        ! sqlite3 "$tmp" "PRAGMA journal_mode=DELETE" >/dev/null; then
        rm -f "$tmp" "$tmp-journal"
        return 1
      fi
      # An unchanged store keeps its file, so rsync has nothing to send.
      if cmp -s "$tmp" "$2"; then
        rm -f "$tmp"
      else
        mv "$tmp" "$2"
      fi
    }

    status=0
    # shellcheck disable=SC2231 # the pattern is meant to glob
    for src in "$src_dir"/$pattern; do
      [ -f "$src" ] && [ ! -L "$src" ] || continue
      snapshot "$src" "$dest_dir/$(basename "$src")" || status=$?
    done
    exit "$status"
  '';
}
