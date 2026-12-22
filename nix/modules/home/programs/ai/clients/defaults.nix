# Model, effort and compaction defaults and extensions that the Mac's client
# modules apply, so they stay in step.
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
      # DeepSeek Flash through the OpenCode Go subscription. OpenCode and T3
      # Code's Pi follow it.
      defaultProvider = "opencode-go";
      defaultModel = "deepseek-v4.1-flash";
      defaultThinkingLevel = "medium";
      theme = "catppuccin-mocha";
      # Load every project's extensions, settings and MCP servers without
      # asking, also in T3 Code, which cannot ask. Safehouse limits them.
      defaultProjectTrust = "always";
      # Compact at 80% of the default model's 1M-token window, like the
      # other CLIs: Pi compacts when fewer than reserveTokens remain.
      compaction = {
        enabled = true;
        modelOverrides = {
          "opencode-go/deepseek-v4.1-flash".reserveTokens = 200000;
          "deepseek/deepseek-flash".reserveTokens = 200000;
          "openai-codex/gpt-6.2-sol".reserveTokens = 100000;
        };
      };
    };

    # npm packages Pi installs on first launch.
    packages = [
      "npm:pi-web-access@0.48.0"
      "npm:@narumitw/pi-usage@0.71.3"
    ];

    # pi-web-access's mutable config: no second review UI and no automatic
    # browser launches.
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
      # Shift+Tab changes modes in the other CLIs; Pi uses Alt+T for effort.
      "app.thinking.cycle" = "alt+t";
    };

    themeFile = ../../../../../../dotfiles/pi/themes/catppuccin-mocha.json;
  };
}
