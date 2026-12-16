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
    usage="Usage: agent-transcripts-sqlite-snapshot SOURCE_DIR PATTERN DEST_DIR [KEEP [SQL]]

    KEEP lists the tables to keep, separated by spaces; the snapshot drops
    every other table and view. SQL then runs on the snapshot, for example
    to delete rows."
    if [ "$#" -lt 3 ] || [ "$#" -gt 5 ]; then
      echo "$usage" >&2
      exit 2
    fi
    [ -d "$1" ] || exit 0
    src_dir=$(realpath "$1") pattern=$2 dest_dir=$3 keep=''${4:-} scrub=''${5:-}
    umask 077
    shopt -s nullglob

    # Plain output whatever the user's ~/.sqliterc sets, such as headers.
    sql() {
      sqlite3 -init /dev/null -batch -noheader -list "$@"
    }

    # Drops what KEEP leaves out and runs SQL, then rebuilds the file so no
    # dropped or deleted data stays in its free pages.
    trim() {
      local drops=""
      if [ -n "$keep" ]; then
        local list
        # shellcheck disable=SC2086 # one table name per word
        list=$(printf "'%s'," $keep)
        drops=$(sql "$1" "
          SELECT 'DROP ' || type || ' IF EXISTS \"' || replace(name, '\"', '\"\"') || '\";'
          FROM sqlite_master
          WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
            AND name NOT IN (''${list%,});")
      fi
      sql "$1" "PRAGMA foreign_keys=OFF; $drops $scrub VACUUM;"
    }

    # $1 is the source database, $2 its snapshot.
    snapshot() {
      mkdir -p "$dest_dir"
      # Hidden, so an upload running meanwhile skips it.
      tmp=$(mktemp "$dest_dir/.$(basename "$2").XXXXXX")
      # The backup API gives a consistent copy while the agent writes. The
      # copy leaves WAL mode, because AgentsView opens stores read-only in a
      # directory it cannot write, where it cannot read a WAL database.
      # sqlite3 takes the target from a dot command, so pass a bare name.
      if ! (cd "$dest_dir" && sql -cmd ".timeout 5000" "$1" ".backup $(basename "$tmp")") ||
        ! sql "$tmp" "PRAGMA journal_mode=DELETE" >/dev/null ||
        ! trim "$tmp"; then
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
