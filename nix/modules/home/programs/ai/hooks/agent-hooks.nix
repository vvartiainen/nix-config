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
  validation = import ../../../../../validation/agent-config-validation.nix { inherit pkgs; };
  # `table` is the key that holds the events in the client's own file.
  generate =
    {
      agent,
      schema,
      table,
    }:
    validation.checkedJson {
      name = "${agent}-hooks";
      inherit schema;
      file = json.generate "${agent}-hooks.json" { ${table} = cfg.${agent}; };
    };
  install =
    {
      agent,
      destination,
      schema ? agent,
      table ? "hooks",
    }:
    ''
      run ${lib.getExe installer} ${
        lib.escapeShellArgs (
          [
            "--table"
            table
            "${generate { inherit agent schema table; }}"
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
          install {
            agent = "claude";
            destination = "${config.programs.claude-code.configDir}/settings.json";
          }
          + install {
            agent = "codex";
            destination = "${config.home.homeDirectory}/.codex/hooks.json";
          }
          # Antigravity keys hooks.json by hook name; ours is one named entry.
          + install {
            agent = "antigravity";
            destination = "${config.home.homeDirectory}/.gemini/config/hooks.json";
            schema = "antigravity-hooks";
            table = "nix-config";
          }
        );
  };
}
