{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  home = config.home.homeDirectory;
  root = inputs.agent-skills;

  # A stable path: the clients record their marketplace source, and a store
  # path would leave them on the previous revision after the pin moves.
  marketplace = "${home}/.local/share/agent-skills";

  plugin = "dev-workflow";
  pluginId = "${plugin}@ville-skills";

  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };

  installSkills = pkgs.writeShellApplication {
    name = "agent-vm-install-skills";
    text = builtins.readFile ./install-skills.sh;
  };
in
{
  home.file.".local/share/agent-skills".source = root;

  home.activation = {
    agentSkillsClaude = lib.hm.dag.entryAfter [ "claudeCodeSettings" ] (mergeConfig {
      name = "agent-vm-claude-code-skills";
      schema = "claude";
      path = "${home}/.claude/settings.json";
      settings = {
        extraKnownMarketplaces.ville-skills.source = {
          source = "directory";
          path = marketplace;
        };
        enabledPlugins.${pluginId} = true;
      };
    });

    agentSkillsCodex = lib.hm.dag.entryAfter [ "codexConfig" ] (mergeConfig {
      name = "agent-vm-codex-skills";
      schema = "codex";
      format = "toml";
      path = "${home}/.codex/config.toml";
      settings = {
        marketplaces.ville-skills = {
          source_type = "local";
          source = marketplace;
        };
        plugins.${pluginId}.enabled = true;
      };
    });

    agentSkillsPi = lib.hm.dag.entryAfter [ "piSettings" ] (mergeConfig {
      name = "agent-vm-pi-skills";
      schema = "pi-settings";
      path = "${home}/.pi/agent/settings.json";
      settings.skills = map (name: "${marketplace}/plugins/${plugin}/skills/${name}") (
        builtins.attrNames (builtins.readDir "${root}/plugins/${plugin}/skills")
      );
    });

    agentSkillsInstall = lib.hm.dag.entryAfter [ "agentSkillsClaude" "agentSkillsCodex" ] ''
      run ${lib.getExe installSkills} ${
        lib.escapeShellArgs [
          (lib.getExe pkgs.claude-code)
          (lib.getExe pkgs.codex)
          marketplace
          pluginId
        ]
      }
    '';
  };
}
