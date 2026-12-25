{
  claude = {
    model = "opus";
    effortLevel = "medium";
    autoCompactEnabled = true;
    env.CLAUDE_AUTOCOMPACT_PCT_OVERRIDE = "80";
  };

  codex = {
    model = "gpt-6.2-sol";
    model_reasoning_effort = "medium";
    plan_mode_reasoning_effort = "high";
    model_auto_compact_token_limit = 400000;
  };

  pi = {
    settings = {
      defaultProvider = "opencode-go";
      defaultModel = "deepseek-v4.1-flash";
      defaultThinkingLevel = "medium";
      theme = "catppuccin-mocha";
      # Trusts every project's extensions and MCP servers; only Safehouse limits them.
      defaultProjectTrust = "always";
      # Pi compacts when fewer than reserveTokens remain: 80% of each window.
      compaction = {
        enabled = true;
        modelOverrides = {
          "opencode-go/deepseek-v4.1-flash".reserveTokens = 200000;
          "deepseek/deepseek-flash".reserveTokens = 200000;
          "openai-codex/gpt-6.2-sol".reserveTokens = 100000;
        };
      };
    };

    packages = [
      "npm:pi-web-access@0.48.0"
      "npm:@narumitw/pi-usage@0.71.3"
    ];

    webSearch = {
      workflow = "none";
      autoOpenBrowser = false;
      allowBrowserCookies = false;
    };

    keybindings = {
      "$schema" = "https://pi.dev/schemas/keybindings.schema.json";
      "app.model.select" = [
        "alt+p"
        "ctrl+l"
      ];
      "app.thinking.cycle" = "alt+t";
    };

    themeFile = ../../../../../../dotfiles/pi/themes/catppuccin-mocha.json;
  };
}
