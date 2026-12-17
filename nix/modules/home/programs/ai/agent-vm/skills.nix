systemSkillConfig:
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
  agentctl = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;
  agentctlExe = lib.getExe' agentctl "agentctl";

  # A stable path: the clients record their marketplace source, and a store
  # path would leave them on the previous revision after the pin moves. The
  # agent-hub plugin's hook commands assume NixOS/nix-darwin's
  # /etc/profiles/per-user profile; the VM's standalone Home Manager only has
  # ~/.nix-profile, so point them at the VM's agentctl.
  marketplace = "${home}/.local/share/agent-skills";
  marketplaceSource = pkgs.runCommandLocal "agent-vm-agent-skills" { } ''
    mkdir -p "$out"
    cp -R ${root}/. "$out/"
    chmod -R u+w "$out"
    for file in "$out"/plugins/agent-hub/hooks/*.json; do
      substituteInPlace "$file" \
        --replace-fail '/etc/profiles/per-user/''${USER:-$(id -un)}/bin/agentctl' '${agentctlExe}'
    done
  '';

  inherit (selection) vmPlugins;
  pluginIds = map (plugin: "${plugin}@ville-skills") vmPlugins;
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
  # Every skill link the VM exposes, including the agent-hub skill from
  # guest.nix; Codex reads the plugins' copies instead.
  userSkills = builtins.filter (name: lib.hasPrefix ".agents/skills/" name) (
    builtins.attrNames config.home.file
  );

  userSkillConfig = map (path: {
    path = "${home}/${path}/SKILL.md";
    enabled = false;
  }) userSkills;

  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };

  installSkills = pkgs.writeShellApplication {
    name = "agent-vm-install-skills";
    text = builtins.readFile ./install-skills.sh;
  };
in
{
  home.file = {
    ".local/share/agent-skills".source = marketplaceSource;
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
        skills.config = userSkillConfig;
      };
    });

    # merge-config replaces arrays, so the final write must include both
    # the bundled skills and the links disabled above.
    codexSkillsConfig = lib.hm.dag.entryAfter [ "codexConfig" "agentSkillsCodex" ] (mergeConfig {
      name = "agent-vm-codex-skills-config";
      schema = "codex";
      format = "toml";
      path = "${home}/.codex/config.toml";
      settings.skills.config = systemSkillConfig ++ userSkillConfig;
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
