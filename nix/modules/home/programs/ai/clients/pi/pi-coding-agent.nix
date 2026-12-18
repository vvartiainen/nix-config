{
  lib,
  pkgs,
  config,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  agentSkills = import ../../shared/skills/pi-skills.nix { inherit config; };
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  defaults = (import ../../shared/client-defaults.nix).pi;
in
{
  imports = [ ./pi-sandbox.nix ];

  programs.pi-coding-agent = {
    enable = true;
    context = instructions.text + ''

      ## Pi on macOS

      Run long commands in the foreground with a timeout. Safehouse blocks
      `ps` and `nohup` can fail to detach even after approval. Report sandbox
      denials as blocked checks and include the denied operation.
    '';

    # Pi installs configured npm packages on first launch. Make npm/npx
    # available to both the package manager and extensions such as MCP.
    extraPackages = [ pkgs.nodejs ];

    # MCP is built in. Projects list their servers in .pi/mcp.json.
    settings = defaults.settings // {
      skills = agentSkills.paths;
      inherit (agentSkills) extensions;

      packages = [ "npm:@gotgenes/pi-permission-system@42.0.0" ] ++ defaults.packages;
    };

    inherit (defaults) keybindings;
  };

  # Preserve provider keys and other user settings in the extension's mutable
  # config.
  home.activation.piWebSearchConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "pi-web-search";
    path = "${config.programs.pi-coding-agent.configDir}/web-search.json";
    settings = defaults.webSearch;
  });

  home.file.".pi/agent/themes/catppuccin-mocha.json".source = defaults.themeFile;
}
