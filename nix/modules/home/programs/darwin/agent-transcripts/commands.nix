{
  lib,
  pkgs,
  home,
  xdg,
  localHostName,
  probeHost,
  sshProgram,
}:
let
  archiveDir = "${xdg.dataHome}/agent-transcripts";

  sqliteSnapshot = import ./sqlite-snapshot.nix { inherit pkgs; };

  # The snapshot keeps only what AgentsView reads, dropping accounts and credentials.
  opencodeTables = lib.escapeShellArg "project session message part session_v2 session_message session_part kv";
  opencodeScrub = lib.escapeShellArg "DELETE FROM kv WHERE key <> 'migration.v1-v2';";

  archive = pkgs.writeShellApplication {
    name = "agent-transcripts-archive";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.rsync
      pkgs.zstd
    ];
    text = ''
      umask 077
      host=$(${localHostName})
      dest="${archiveDir}/$host"

      jsonl=(--include='*/' --include='*.jsonl' --exclude='*')
      antigravity_sessions=(
        --include='/annotations/' --include='/annotations/*.pbtxt'
        --include='/conversations/' --include='/conversations/*.pb'
        --include='/conversations/*.trajectory.json'
        --include='/implicit/' --include='/implicit/*.pb'
        --include='/implicit/*.trajectory.json'
        --include='/brain/' --include='/brain/*/'
        --include='/brain/*/*.md' --include='/brain/*/*.md.metadata.json'
        --include='/brain/*/.system_generated/'
        --include='/brain/*/.system_generated/logs/'
        --include='/brain/*/.system_generated/logs/transcript.jsonl'
        --exclude='*'
      )
      antigravity=(
        --include='/history.jsonl'
        --include='/cache/' --include='/cache/last_conversations.json'
        "''${antigravity_sessions[@]}"
      )

      copy() {
        local name=$1 src=$2
        shift 2
        [ -d "$src" ] || return 0
        mkdir -p "$dest/$name"
        rsync -a --prune-empty-dirs "$@" "$src/" "$dest/$name/"
      }

      # rsync exits 24 when a file vanishes; the next run finds it.
      copy_codex() {
        local code=0
        copy "$1" "$2" --append-verify "''${@:3}" || code=$?
        [ "$code" -eq 24 ] || return "$code"
      }

      # Equal mtimes mean the copy is current: this sets them after each comparison.
      unpack_rollout() {
        local tmp
        [ "$2" -nt "$1" ] || [ "$2" -ot "$1" ] || return 0
        mkdir -p "''${2%/*}" || return
        # Hidden, so an upload running meanwhile skips it.
        tmp=$(mktemp "$dest/.codex.XXXXXX") || return
        if ! zstd -dqc -- "$1" > "$tmp" || ! touch -r "$1" "$tmp"; then
          rm -f "$tmp"
          [ -e "$1" ] || return 0
          echo "Cannot decompress $1" >&2
          return 1
        fi
        if [ ! -e "$2" ] || [ "$(stat -c %s "$tmp")" -gt "$(stat -c %s "$2")" ]; then
          mv -f "$tmp" "$2"
        else
          touch -r "$tmp" "$2"
          rm -f "$tmp"
        fi
      }

      # AgentsView prefers a dated copy to a flat one, even a shorter one.
      file_rollouts() {
        local src=$1 file name day failed=0
        local -A days=()
        shift
        for file in "$@"; do
          name=''${file##*/}
          if [[ "$name" =~ ^rollout-([0-9]{4})-([0-9]{2})-([0-9]{2})T.*\.jsonl(\.zst)?$ ]]; then
            day="''${BASH_REMATCH[1]}/''${BASH_REMATCH[2]}/''${BASH_REMATCH[3]}"
            if [[ "$name" == *.zst ]]; then
              unpack_rollout "$file" "$dest/codex/$day/''${name%.zst}" || failed=1
            else
              days[$day]=1
            fi
          elif [[ "$name" != *.tmp ]]; then
            echo "Not archived, expected rollout-YYYY-MM-DDT*.jsonl[.zst]: $file" >&2
            failed=1
          fi
        done
        for day in "''${!days[@]}"; do
          copy_codex "codex/$day" "$src" \
            --include="/rollout-''${day//\//-}T*.jsonl" --exclude='*' || failed=$?
        done
        return "$failed"
      }

      # Read sessions/ before archived_sessions/, the direction files move, so none is missed.
      archive_codex() {
        local sessions=$1/sessions archived=$1/archived_sessions failed=0
        copy_codex codex "$sessions" "''${jsonl[@]}" || failed=$?
        file_rollouts "$sessions" "$sessions"/**/*.jsonl.zst || failed=$?
        if [ -d "$archived" ] && [ ! -r "$archived" ]; then
          echo "Cannot read $archived" >&2
          failed=1
        fi
        file_rollouts "$archived" "$archived"/* || failed=$?
        return "$failed"
      }

      snapshot() {
        ${lib.getExe sqliteSnapshot} "$2" "$3" "$dest/$1" "''${@:4}"
      }

      status=0
      shopt -s nullglob globstar
      copy claude "${home}/.claude/projects" "''${jsonl[@]}" || status=$?
      archive_codex "${home}/.codex" || status=$?
      copy copilot/session-state "${home}/.copilot/session-state" "''${jsonl[@]}" \
        || status=$?
      copy pi "${home}/.pi/agent/sessions" "''${jsonl[@]}" || status=$?
      # Only OpenCode's database: its directory also holds auth.json.
      snapshot opencode "${xdg.dataHome}/opencode" opencode.db \
        ${opencodeTables} ${opencodeScrub} || status=$?
      agy="${home}/.gemini/antigravity-cli"
      copy antigravity-cli "$agy" "''${antigravity[@]}" || status=$?
      snapshot antigravity-cli "$agy" conversation_summaries.db || status=$?
      snapshot antigravity-cli/conversations "$agy/conversations" '*.db' || status=$?
      # Merge only UUID-keyed session files: profiles also hold settings and tokens.
      for acp in "${home}/.t3/userdata/providers/antigravity"/*/antigravity-acp; do
        [ -d "$acp" ] || continue
        copy antigravity-cli "$acp" "''${antigravity_sessions[@]}" || status=$?
        snapshot antigravity-cli/conversations "$acp/conversations" '*.db' || status=$?
      done
      exit "$status"
    '';
  };

  # The caller sets AGENT_TRANSCRIPTS_KEY, as rsync cannot pass a key to ssh.
  uploadSsh = pkgs.writeShellScript "agent-transcripts-ssh" ''
    exec ${sshProgram} -p 2223 \
      -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes \
      -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=2 \
      -i "$AGENT_TRANSCRIPTS_KEY" "$@"
  '';

  upload = pkgs.writeShellApplication {
    name = "agent-transcripts-upload";
    runtimeInputs = [ pkgs.rsync ];
    text = ''
      umask 077
      args=()
      if [ "$#" -gt 1 ]; then
        echo "Usage: agent-transcripts-upload [--dry-run]" >&2
        exit 2
      fi
      case "''${1:-}" in
        "") ;;
        --dry-run) args+=(--dry-run --itemize-changes) ;;
        *) echo "Usage: agent-transcripts-upload [--dry-run]" >&2; exit 2 ;;
      esac
      target=${lib.escapeShellArg "${xdg.configHome}/agent-transcripts/upload-host"}
      [ -f "$target" ] || exit 0
      IFS= read -r upload_host < "$target" || true
      if [[ ! "$upload_host" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]]; then
        echo "Invalid hostname in $target" >&2
        exit 1
      fi

      ${probeHost} "$upload_host" 2223 >/dev/null 2>&1 || exit 0

      status=0
      ${lib.getExe archive} || status=$?

      # Never send symlinks or propagate local deletions.
      send() {
        [ -d "$1" ] || return 0
        AGENT_TRANSCRIPTS_KEY="$2" rsync -rtz --timeout=300 --prune-empty-dirs \
          --chmod=D750,F640 \
          --include='/antigravity-cli/brain/*/.system_generated/' \
          --exclude='.*' \
          --include='/claude/' --include='/codex/' --include='/pi/' \
          --include='/copilot/' --include='/copilot/session-state/' \
          --exclude='/copilot/*' \
          --include='/opencode/' --include='/opencode/opencode.db' \
          --exclude='/opencode/*' \
          --include='/antigravity-cli/***' \
          --exclude='/*' --include='*/' --include='*.jsonl' --exclude='*' \
          -e ${uploadSsh} "''${args[@]}" "$1/" "upload@$upload_host:."
      }

      send "${archiveDir}/$(${localHostName})" ${lib.escapeShellArg "${home}/.ssh/agent-transcripts"} \
        || status=$?
      exit "$status"
    '';
  };
in
{
  inherit archive upload;
}
