{
  config,
  lib,
  pkgs,
  ...
}:
let
  refresh = pkgs.writeShellApplication {
    name = "refresh-agent-skills";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.jq
    ];
    text = builtins.readFile ./refresh-agent-skills.sh;
  };
  inherit (config.home) homeDirectory;
  sshAgent = lib.replaceStrings [ "$HOME" "\${HOME}" ] [ homeDirectory homeDirectory ] (
    config.home.sessionVariables.SSH_AUTH_SOCK or ""
  );
in
{
  home.activation.refreshAgentSkills = lib.hm.dag.entryAfter [ "agentConfigValidation" ] ''
    (
      if [[ -S ${lib.escapeShellArg sshAgent} ]]; then
        export SSH_AUTH_SOCK=${lib.escapeShellArg sshAgent}
      fi
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
      export CODEX_HOME=${lib.escapeShellArg "${homeDirectory}/.codex"}
      run ${lib.getExe refresh}
    )
  '';
}
