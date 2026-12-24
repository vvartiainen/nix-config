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
  # Append-only copy of agent session transcripts for later analysis. The
  # agents prune or rewrite their own stores; the JSONL copies never delete.
  # SQLite stores are the exception: each run replaces their snapshot.
  archiveDir = "${xdg.dataHome}/agent-transcripts";

  sqliteSnapshot = import ./sqlite-snapshot.nix { inherit pkgs; };

  # The OpenCode tables AgentsView reads, and of kv only the key it reads.
  # The snapshot drops the rest, such as accounts and credentials.
  opencodeTables = lib.escapeShellArg "project session message part session_v2 session_message session_part kv";
  opencodeScrub = lib.escapeShellArg "DELETE FROM kv WHERE key <> 'migration.v1-v2';";

  archive = pkgs.writeShellApplication {
    name = "agent-transcripts-archive";
    runtimeInputs = [ pkgs.rsync ];
    text = ''
      umask 077
      host=$(${localHostName})
      dest="${archiveDir}/$host"

      jsonl=(--include='*/' --include='*.jsonl' --exclude='*')
      # The Antigravity CLI files AgentsView reads, besides the SQLite stores
      # snapshotted below. Its settings and other state stay put.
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

      # $1 is the archive directory, $2 the source; the rest are filters.
      copy() {
        local name=$1 src=$2
        shift 2
        [ -d "$src" ] || return 0
        mkdir -p "$dest/$name"
        rsync -a --prune-empty-dirs "$@" "$src/" "$dest/$name/"
      }

      # Codex sessions move between directories, so extend a shorter copy but
      # leave one alone that is already as long or longer than its source.
      codex=(--append-verify)

      # Codex moves a rollout from sessions/YYYY/MM/DD/ into this flat
      # directory when its thread is archived. File it under the date in its
      # name, where Codex restores it to, so it updates any earlier copy.
      # AgentsView prefers a dated copy to a flat one, even a shorter one.
      copy_codex_archived() {
        local src=$1 file day failed=0
        local -A days=()
        [ -d "$src" ] || return 0
        if [ ! -r "$src" ]; then
          echo "Cannot read $src" >&2
          return 1
        fi
        for file in "$src"/*; do
          if [ -f "$file" ] &&
            [[ "''${file##*/}" =~ ^rollout-([0-9]{4})-([0-9]{2})-([0-9]{2})T.*\.jsonl$ ]]; then
            days["''${BASH_REMATCH[1]}/''${BASH_REMATCH[2]}/''${BASH_REMATCH[3]}"]=1
          else
            echo "Not archived, expected rollout-YYYY-MM-DDT*.jsonl: $file" >&2
            failed=1
          fi
        done
        for day in "''${!days[@]}"; do
          copy "codex/$day" "$src" "''${codex[@]}" \
            --include="/rollout-''${day//\//-}T*.jsonl" --exclude='*' || failed=$?
        done
        return "$failed"
      }

      # Agents that rewrite a database in place keep their latest snapshot.
      # Arguments: archive directory, source directory, pattern, then the
      # tables to keep and SQL to run, as for the snapshot script.
      snapshot() {
        ${lib.getExe sqliteSnapshot} "$2" "$3" "$dest/$1" "''${@:4}"
      }

      # Each archive directory is the root AgentsView reads for that agent.
      # One failed copy does not stop the others; the exit status shows it.
      status=0
      shopt -s nullglob
      copy claude "${home}/.claude/projects" "''${jsonl[@]}" || status=$?
      copy codex "${home}/.codex/sessions" "''${codex[@]}" "''${jsonl[@]}" || status=$?
      copy_codex_archived "${home}/.codex/archived_sessions" || status=$?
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
      # T3 Code runs Antigravity ACP in per-profile app-data directories. Merge
      # only their UUID-keyed session files into antigravity-cli so profile
      # settings, tokens and the CLI's own index files stay untouched.
      for acp in "${home}/.t3/userdata/providers/antigravity"/*/antigravity-acp; do
        [ -d "$acp" ] || continue
        copy antigravity-cli "$acp" "''${antigravity_sessions[@]}" || status=$?
        snapshot antigravity-cli/conversations "$acp/conversations" '*.db' || status=$?
      done
      exit "$status"
    '';
  };

  # rsync cannot pass a key to its remote shell, so the caller sets
  # AGENT_TRANSCRIPTS_KEY. One script serves every machine's key.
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

      # No LAN/tailnet route (or unavailable endpoint) is a quiet skip.
      # Authentication and transfer errors after this check remain visible.
      ${probeHost} "$upload_host" 2223 >/dev/null 2>&1 || exit 0

      # A failed archive, such as a VM pull cut off mid-transfer, still
      # uploads what is archived and fails the run afterwards.
      status=0
      ${lib.getExe archive} || status=$?

      # The homelab names a machine by the key that uploads. Match its
      # supported providers and the layout AgentsView reads for each; never
      # send symlinks or propagate local deletions. Interrupted uploads
      # retry next hour.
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
