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
  selection = import ../shared/skills/marketplace-skills.nix;

  # A stable path: the clients record their marketplace source, and a store
  # path would leave them on the previous revision after the pin moves.
  marketplace = "${home}/.local/share/agent-skills";

  inherit (selection) plugins;
  pluginIds = map (plugin: "${plugin}@ville-skills") plugins;
  # The same reviewed subset as the Mac's Pi, without Mac-only skills.
  # Antigravity CLI, OpenCode and Pi read these. Codex reads them too, so its
  # config turns them off in favour of the plugin's copies.
  skillFiles = lib.listToAttrs (
    lib.concatLists (
      lib.mapAttrsToList (
        plugin: skills:
        map (skill: {
          name = ".agents/skills/${skill}";
          value.source = "${root}/plugins/${plugin}/skills/${skill}";
        }) skills
      ) selection.withoutMacOnly
    )
  );
  userSkills = builtins.attrNames skillFiles;

  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };

  installSkills = pkgs.writeShellApplication {
    name = "agent-vm-install-skills";
    text = builtins.readFile ./install-skills.sh;
  };
in
{
  home.file = {
    ".local/share/agent-skills".source = root;
  }
  // skillFiles;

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
        enabledPlugins = lib.genAttrs pluginIds (_: true);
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
        plugins = lib.genAttrs pluginIds (_: {
          enabled = true;
        });
        skills.config = map (path: {
          path = "${home}/${path}/SKILL.md";
          enabled = false;
        }) userSkills;
      };
    });

    # Pi finds the skills in ~/.agents/skills; this removes the paths that
    # earlier versions listed, which would load each skill twice.
    agentSkillsPi = lib.hm.dag.entryAfter [ "piSettings" ] (mergeConfig {
      name = "agent-vm-pi-skills";
      schema = "pi-settings";
      path = "${home}/.pi/agent/settings.json";
      settings = { };
    });

    agentSkillsInstall = lib.hm.dag.entryAfter [ "agentSkillsClaude" "agentSkillsCodex" ] (
      lib.concatMapStringsSep "\n" (pluginId: ''
        run ${lib.getExe installSkills} ${
          lib.escapeShellArgs [
            (lib.getExe pkgs.claude-code)
            (lib.getExe pkgs.codex)
            marketplace
            pluginId
          ]
        }
      '') pluginIds
    );
  };
}
