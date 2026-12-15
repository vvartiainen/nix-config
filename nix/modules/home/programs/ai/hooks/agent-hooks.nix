{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.agentHooks;
  json = pkgs.formats.json { };
  installer = pkgs.writeShellScriptBin "nix-config-install-agent-hooks" ''
    exec ${pkgs.python3}/bin/python3 ${./agent-hooks.py} "$@"
  '';
  generate = agent: json.generate "${agent}-hooks.json" { hooks = cfg.${agent}; };
  install = agent: destination: options: ''
    run ${lib.getExe installer} ${
      lib.escapeShellArgs (
        options
        ++ [
          "${generate agent}"
          destination
        ]
        ++ cfg.commandMarkers
      )
    }
  '';
in
{
  imports = [ ./pipeline-status.nix ];

  options.agentHooks = {
    commandMarkers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Stable command fragments identifying hooks managed by this configuration.";
    };
  }
  // lib.genAttrs [ "codex" "claude" "copilot" "antigravity" ] (
    _:
    lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.attrs);
      default = { };
      description = "Native event hooks, merged from the modules that consume agent events.";
    }
  );

  config.agentHooks.commandMarkers = [
    # Removes hooks left by the retired terminal status reporter; agents now
    # report terminal status natively.
    "/bin/nix-config-terminal-status report "
  ];

  config.home = {
    file."${config.programs.github-copilot-cli.configDir}/hooks/nix-config.json" =
      lib.mkIf (cfg.copilot != { })
        {
          source = json.generate "copilot-hooks.json" {
            version = 1;
            hooks = cfg.copilot;
          };
        };

    # Integrations reconcile their own hooks first; preserve those and all
    # user hooks while replacing the handlers registered through agentHooks.
    activation.agentHooks =
      lib.hm.dag.entryAfter
        [
          "claudeCodeConfig"
          "codexMutableConfig"
          "rexAgentHooks"
          "antigravityConfig"
        ]
        (
          install "claude" "${config.programs.claude-code.configDir}/settings.json" [ ]
          + install "codex" "${config.home.homeDirectory}/.codex/hooks.json" [ ]
          # Antigravity keys hooks.json by hook name; ours is one named entry.
          + install "antigravity" "${config.home.homeDirectory}/.gemini/config/hooks.json" [
            "--table"
            "nix-config"
          ]
        );
  };
}
