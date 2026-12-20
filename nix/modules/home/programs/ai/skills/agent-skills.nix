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
  forge = import ../forge { inherit config lib pkgs; };
  # The marketplaces are registered with SSH URLs. The agents' Git config
  # rewrites them to HTTPS with the read-only token, so activation needs
  # neither the SSH agent nor a 1Password prompt.
  forgeEnv = forge.env { GIT_CONFIG_COUNT = "0"; };
in
{
  home.activation.refreshAgentSkills = lib.hm.dag.entryAfter [ "agentConfigValidation" ] ''
    (
      ${lib.toShellVars forgeEnv}
      export ${lib.concatStringsSep " " (lib.attrNames forgeEnv)}
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
      export CODEX_HOME=${lib.escapeShellArg "${homeDirectory}/.codex"}
      run ${lib.getExe refresh}
    )
  '';
}
