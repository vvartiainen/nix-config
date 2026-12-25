{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  settings = import ./settings.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  gemini = "${config.home.homeDirectory}/.gemini";
in
{
  home.file.".gemini/AGENTS.md".text = instructions.text;

  home.activation.antigravityConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "antigravity-cli-settings";
      path = "${gemini}/antigravity-cli/settings.json";
      settings = settings.cli // settings.sandbox;
      mergeStringLists = map (list: [
        "permissions"
        list
      ]) (builtins.attrNames settings.rules);
    }
    + mergeConfig {
      name = "antigravity-mcp";
      path = "${gemini}/config/mcp_config.json";
      settings.mcpServers = settings.mcpServers;
    }
  );
}
