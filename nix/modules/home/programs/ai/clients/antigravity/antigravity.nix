# Antigravity CLI (`agy`), installed by the Homebrew cask. It rewrites its
# settings.json at every start and on each /config or permission prompt, and
# `agy mcp` and /hooks edit the shared files under ~/.gemini/config, so
# activation merges into regular files instead of linking store paths.
# https://antigravity.google/docs/settings (CLI tab).
{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  settings = import ./settings.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  gemini = "${config.home.homeDirectory}/.gemini";
  pipelineStatus = pkgs.writeShellScript "nix-config-pipeline-status-antigravity" ''
    exec ${pkgs.python3}/bin/python3 -I ${../../hooks/pipeline-status.py} --antigravity
  '';
in
{
  agentHooks = {
    commandMarkers = [ "nix-config-pipeline-status-antigravity" ];
    antigravity.PreToolUse = [
      {
        matcher = "run_command";
        hooks = [
          {
            type = "command";
            command = "${pipelineStatus}";
            timeout = 5;
          }
        ];
      }
    ];
  };

  # Global rules; the CLI and T3's profile both read this file. Skills come
  # from ~/.agents/skills, which the CLI reads natively.
  home.file.".gemini/AGENTS.md".text = instructions.text;

  home.activation.antigravityConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "antigravity-cli-settings";
      path = "${gemini}/antigravity-cli/settings.json";
      settings = settings.cli // settings.sandbox;
      # Keep rules saved from "always allow" prompts.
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
