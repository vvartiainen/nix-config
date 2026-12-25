{
  lib,
  pkgs,
  config,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
  agentSkills = import ../../skills/pi-skills.nix { inherit config; };
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  defaults = (import ../defaults.nix).pi;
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

    extraPackages = [ pkgs.nodejs ];

    settings = defaults.settings // {
      skills = agentSkills.paths;
      inherit (agentSkills) extensions;

      packages = [ "npm:@gotgenes/pi-permission-system@52.1.0" ] ++ defaults.packages;
    };

    inherit (defaults) keybindings;
  };

  home.activation.piWebSearchConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "pi-web-search";
    path = "${config.programs.pi-coding-agent.configDir}/web-search.json";
    settings = defaults.webSearch;
  });

  home.file.".pi/agent/themes/catppuccin-mocha.json".source = defaults.themeFile;
}
