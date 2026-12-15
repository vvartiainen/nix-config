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
  archiveDir = "${xdg.dataHome}/agent-transcripts";

  # The VM's name in ssh_config, its archive directory and, through its own
  # upload key, its machine name in AgentsView.
  vmMachine = "agent-vm";

  vmSsh = pkgs.writeShellScript "agent-transcripts-vm-ssh" ''
    exec ${sshProgram} -o BatchMode=yes -o ConnectTimeout=5 \
      -o ServerAliveInterval=30 -o ServerAliveCountMax=2 "$@"
  '';

  archive = pkgs.writeShellApplication {
    name = "agent-transcripts-archive";
    runtimeInputs = [ pkgs.rsync ];
    text = ''
      umask 077
      host=$(${localHostName})
      dest="${archiveDir}/$host"

      copy() {
        [ -d "$2" ] || return 0
        mkdir -p "$dest/$1"
        rsync -a --prune-empty-dirs \
          --include='*/' --include='*.jsonl' --exclude='*' \
          "$2/" "$dest/$1/"
      }

      copy claude "${home}/.claude/projects"
      copy codex "${home}/.codex/sessions"
      copy copilot "${home}/.copilot/session-state"
      copy pi "${home}/.pi/agent/sessions"
    ''
    + lib.optionalString agentVm ''

      # The guest cannot reach the Mac, so the Mac pulls. A stopped VM is a
      # quiet skip; transfer errors after the probe stay visible in the exit
      # status, and one failed pull does not stop the others.
      vm="${archiveDir}/${vmMachine}"
      ${vmSsh} ${vmMachine} true >/dev/null 2>&1 || exit 0

      # The guest is less trusted than the Mac: copy regular files only,
      # without its links, devices, owners or modes.
      pull() {
        ${vmSsh} ${vmMachine} test -d "$2" >/dev/null 2>&1 || return 0
        mkdir -p "$vm/$1"
        rsync -rt --prune-empty-dirs --timeout=300 --chmod=D700,F600 \
          -e ${vmSsh} \
          --include='*/' --include='*.jsonl' --exclude='*' \
          "${vmMachine}:$2/" "$vm/$1/"
      }

      status=0
      pull claude .claude/projects || status=$?
      pull codex .codex/sessions || status=$?
      pull pi .pi/agent/sessions || status=$?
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
      # supported providers; never send symlinks or propagate local deletions.
      # Interrupted uploads retry next hour.
      send() {
        [ -d "$1" ] || return 0
        AGENT_TRANSCRIPTS_KEY="$2" rsync -rtz --timeout=300 --prune-empty-dirs \
          --chmod=D750,F640 \
          --exclude='.*' \
          --include='/claude/' --include='/codex/' --include='/pi/' \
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
  inherit archive upload;
}
