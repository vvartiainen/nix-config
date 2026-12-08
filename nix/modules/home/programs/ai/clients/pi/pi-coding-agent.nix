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
in
{
  imports = [ ./pi-sandbox.nix ];

  programs.pi-coding-agent = {
    enable = true;
    context = instructions.text;

    # Pi installs configured npm packages on first launch. Make npm/npx
    # available to both the package manager and extensions such as MCP.
    extraPackages = [ pkgs.nodejs ];

    # MCP is built in. Projects list their servers in .pi/mcp.json.
    settings = {
      theme = "catppuccin-mocha";
      defaultProvider = "deepseek";
      defaultModel = "deepseek-flash";
      defaultThinkingLevel = "medium";
      # Compact at 80% of the default model's 1M-token window, like the
      # other CLIs: Pi compacts when fewer than reserveTokens remain.
      compaction = {
        enabled = true;
        modelOverrides."deepseek/deepseek-flash".reserveTokens = 200000;
        modelOverrides."openai-codex/gpt-6.2-sol".reserveTokens = 100000;
      };

      # ville-skills skills, the same as the other clients (see
      # shared/skills/pi-skills.nix).
      skills = agentSkills.paths;

      packages = [
        # The workstation plugin's Pi package: Rex activity reporting, which
        # the launcher around the sandbox places the pane for.
        "${agentSkills.root}/workstation/pi"
        "npm:@gotgenes/pi-permission-system@42.0.0"
        "npm:pi-web-access@0.40.0"
        # Subscription 5h/weekly limits in the footer and /usage, like the
        # Claude Code status line and Codex limit items.
        "npm:@narumitw/pi-usage@0.64.1"
      ];
    };

    keybindings = {
      "$schema" = "https://pi.dev/schemas/keybindings.schema.json";
      "app.model.select" = [
        "alt+p"
        "ctrl+l"
      ];
      # Shift+Tab changes modes in the other CLIs; Pi uses Alt+T for effort.
      "app.thinking.cycle" = "alt+t";
    };
  };

  # Preserve provider keys and other user settings in the extension's mutable
  # config, while avoiding a second review UI and automatic browser launches.
  home.activation.piWebSearchConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "pi-web-search";
    path = "${config.programs.pi-coding-agent.configDir}/web-search.json";
    settings = {
      workflow = "none";
      autoOpenBrowser = false;
      allowBrowserCookies = false;
    };
  });

  home.file.".pi/agent/themes/catppuccin-mocha.json".source =
    ../../../../../../../dotfiles/pi/themes/catppuccin-mocha.json;
}
