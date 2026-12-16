{
  lib,
  pkgs,
  home,
  xdg,
  localHostName,
  probeHost,
  sshProgram,
  # Also pull and upload the agent VM's transcripts (host data `agentVm`).
  agentVm ? false,
}:
let
  # Append-only copy of agent session transcripts for later analysis. The
  # agents prune or rewrite their own stores; the JSONL copies never delete.
  # SQLite stores are the exception: each run replaces their snapshot.
  archiveDir = "${xdg.dataHome}/agent-transcripts";

  # The VM's name in ssh_config, its archive directory and, through its own
  # upload key, its machine name in AgentsView.
  vmMachine = "agent-vm";

  sqliteSnapshot = import ./sqlite-snapshot.nix { inherit pkgs; };
  # Relative to the guest's home: where guest.nix links sqliteSnapshot, and
  # where the guest leaves its snapshots for the Mac to pull.
  vmSqliteSnapshot = ".local/bin/agent-transcripts-sqlite-snapshot";
  vmSnapshotDir = ".cache/agent-transcripts";

  # The OpenCode tables AgentsView reads, and of kv only the key it reads.
  # The snapshot drops the rest, such as accounts and credentials.
  opencodeTables = lib.escapeShellArg "project session message part session_v2 session_message session_part kv";
  opencodeScrub = lib.escapeShellArg "DELETE FROM kv WHERE key <> 'migration.v1-v2';";

  # The VM's key file needs no agent. Without IdentityAgent=none, ssh asks
  # the 1Password agent, which holds the same key but refuses to sign while
  # locked, so background runs log failures. On the command line, it wins
  # over a `Host *` IdentityAgent in ~/.ssh/config.
  vmSsh = pkgs.writeShellScript "agent-transcripts-vm-ssh" ''
    exec ${sshProgram} -o BatchMode=yes -o IdentityAgent=none -o ConnectTimeout=5 \
      -o ServerAliveInterval=30 -o ServerAliveCountMax=2 "$@"
  '';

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
      antigravity=(
        --include='/history.jsonl'
        --include='/cache/' --include='/cache/last_conversations.json'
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

      # $1 is the archive directory, $2 the source; the rest are filters.
      copy() {
        local name=$1 src=$2
        shift 2
        [ -d "$src" ] || return 0
        mkdir -p "$dest/$name"
        rsync -a --prune-empty-dirs "$@" "$src/" "$dest/$name/"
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
      copy claude "${home}/.claude/projects" "''${jsonl[@]}" || status=$?
      copy codex "${home}/.codex/sessions" "''${jsonl[@]}" || status=$?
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
    ''
    + lib.optionalString agentVm ''

      # The guest cannot reach the Mac, so the Mac pulls. A stopped VM is a
      # quiet skip; transfer errors after the probe stay visible in the exit
      # status, and one failed pull does not stop the others.
      vm="${archiveDir}/${vmMachine}"
      ${vmSsh} ${vmMachine} true >/dev/null 2>&1 || exit "$status"

      # The guest is less trusted than the Mac: copy regular files only,
      # without its links, devices, owners or modes. Arguments as for copy.
      pull() {
        local name=$1 src=$2
        shift 2
        ${vmSsh} ${vmMachine} test -d "$src" >/dev/null 2>&1 || return 0
        mkdir -p "$vm/$name"
        rsync -rt --prune-empty-dirs --timeout=300 --chmod=D700,F600 \
          -e ${vmSsh} "$@" "${vmMachine}:$src/" "$vm/$name/"
      }

      # The guest snapshots its stores into ${vmSnapshotDir} with the script
      # its home configuration installs (guest.nix), for the pull below.
      vm_snapshot() {
        ${vmSsh} ${vmMachine} \
          "$(printf '%q ' ${vmSqliteSnapshot} "$2" "$3" "${vmSnapshotDir}/$1" "''${@:4}")"
      }

      pull claude .claude/projects "''${jsonl[@]}" || status=$?
      pull codex .codex/sessions "''${jsonl[@]}" || status=$?
      pull pi .pi/agent/sessions "''${jsonl[@]}" || status=$?
      pull antigravity-cli .gemini/antigravity-cli "''${antigravity[@]}" || status=$?
      vm_snapshot opencode .local/share/opencode opencode.db \
        ${opencodeTables} ${opencodeScrub} || status=$?
      vm_snapshot antigravity-cli .gemini/antigravity-cli conversation_summaries.db \
        || status=$?
      vm_snapshot antigravity-cli/conversations .gemini/antigravity-cli/conversations '*.db' \
        || status=$?
      pull . ${vmSnapshotDir} --exclude='.*' --include='*/' --include='*.db' --exclude='*' \
        || status=$?
    ''
    + ''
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
    ''
    + lib.optionalString agentVm ''
      # Optional: without its own key the VM's transcripts stay local.
      vm_key=${lib.escapeShellArg "${home}/.ssh/agent-transcripts-${vmMachine}"}
      if [ -f "$vm_key" ]; then
        send "${archiveDir}/${vmMachine}" "$vm_key" || status=$?
      fi
    ''
    + ''
      exit "$status"
    '';
  };
in
{
  inherit archive upload sqliteSnapshot;
}
