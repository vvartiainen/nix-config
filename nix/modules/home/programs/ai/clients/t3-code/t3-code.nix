{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  jsonFormat = pkgs.formats.json { };
  piDefaults = (import ../defaults.nix).pi.settings;
  # Pi's own default, so T3's Pi selections bill the same subscription.
  piModel = "${piDefaults.defaultProvider}/${piDefaults.defaultModel}";
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  codexProfile = "t3-workspace";
  codexLauncher = pkgs.writeShellScript "t3-codex" ''
    # Keep Codex as T3's direct child. Only filter app-server's stdin.
    if [[ "''${1-}" == app-server ]]; then
      exec /opt/homebrew/bin/codex "$@" < <(
        exec ${pkgs.python3}/bin/python3 -I ${./codex-turns.py} ${codexProfile}
      )
    fi
    exec /opt/homebrew/bin/codex "$@"
  '';
  antigravityLauncher = import ../antigravity/t3-launcher.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  keybindings = jsonFormat.generate "t3-code-keybindings.json" (
    map (binding: binding // { when = "!terminalFocus && !previewFocus"; }) [
      {
        key = "ctrl+shift+j";
        command = "thread.next";
      }
      {
        key = "ctrl+shift+k";
        command = "thread.previous";
      }
      {
        key = "alt+p";
        command = "modelPicker.toggle";
      }
      {
        key = "alt+t";
        command = "composer.increaseEffort";
      }
      {
        key = "alt+shift+t";
        command = "composer.decreaseEffort";
      }
      {
        key = "ctrl+shift+x";
        command = "thread.stop";
      }
      {
        key = "ctrl+shift+n";
        command = "thread.nextTurn";
      }
      {
        key = "ctrl+shift+p";
        command = "thread.previousTurn";
      }
      {
        key = "ctrl+shift+h";
        command = "navigation.back";
      }
      {
        key = "ctrl+shift+l";
        command = "navigation.forward";
      }
      {
        key = "alt+c";
        command = "chat.citeSelection";
      }
      {
        # T3 derives the ID from the action name in a project's t3.json.
        key = "alt+k";
        command = "script.open-in-kitty.run";
      }
    ]
  );
  mergeKeybindings = pkgs.writeShellScript "t3-code-keybindings" ''
    set -eu
    destination="$1"
    ${pkgs.coreutils}/bin/mkdir -p "$(dirname "$destination")"
    current=/dev/null
    if [ -f "$destination" ]; then current="$destination"; fi
    temporary=$(${pkgs.coreutils}/bin/mktemp "$destination.XXXXXX")
    trap '${pkgs.coreutils}/bin/rm -f "$temporary"' EXIT
    ${pkgs.jq}/bin/jq -s --slurpfile managed ${keybindings} '
      (if length == 0 then [] else .[0] end) |
      if type != "array" then error("T3 keybindings must be an array") else . end |
      map(select(.command as $command | $managed[0] | all(.command != $command)))
      + $managed[0]
    ' "$current" > "$temporary"
    ${pkgs.coreutils}/bin/mv "$temporary" "$destination"
  '';
  # T3 publishes environment themes from regular files in this directory and
  # skips symlinks, so activation copies the palette into place.
  themePath = "${config.home.homeDirectory}/.t3/userdata/themes/catppuccin-mocha.json";
  theme = jsonFormat.generate "t3-code-catppuccin-mocha.json" {
    version = 1;
    id = "catppuccin-mocha";
    name = "Catppuccin Mocha";
    appearance = "dark";
    colors = {
      # Base colors: base, mantle, crust, surface0-2, overlay0-1, subtext0-1.
      canvas = "#1e1e2e";
      chrome = "#181825";
      surface = "#1e1e2e";
      surfaceRaised = "#313244";
      surfaceOverlay = "#45475a";
      border = "#45475a";
      input = "#313244";
      text = "#cdd6f4";
      textMuted = "#a6adc8";
      secondaryLabel = "#bac2de";
      placeholder = "#6c7086";
      iconMuted = "#7f849c";
      muted = "#313244";
      mutedForeground = "#a6adc8";
      secondary = "#45475a";
      secondaryForeground = "#cdd6f4";
      # Accent: mauve, with lavender for hover states.
      focus = "#cba6f7";
      accent = "#cba6f7";
      accentForeground = "#1e1e2e";
      accentSurface = "#cba6f7";
      accentSurfaceForeground = "#1e1e2e";
      update = "#cba6f7";
      updateForeground = "#1e1e2e";
      updateSurface = "#cba6f7";
      # Status: red, yellow and peach.
      error = "#f38ba8";
      errorForeground = "#1e1e2e";
      errorSurface = "#f38ba8";
      warning = "#f9e2af";
      warningForeground = "#1e1e2e";
      warningSurface = "#f9e2af";
      searchMatchBackground = "#f9e2af";
      searchMatchForeground = "#1e1e2e";
      searchMatchActiveBackground = "#fab387";
      searchMatchActiveForeground = "#1e1e2e";
      # Conversation and code surfaces.
      messageSurface = "#181825";
      messageForeground = "#cdd6f4";
      messageAction = "#cba6f7";
      messageActionForeground = "#1e1e2e";
      messageActionHover = "#b4befe";
      codeBackground = "#181825";
      codeForeground = "#cdd6f4";
      # Sidebar and toolbar.
      sidebar = "#11111b";
      sidebarForeground = "#cdd6f4";
      sidebarMutedForeground = "#a6adc8";
      sidebarControlSurface = "#1e1e2e";
      sidebarRowHover = "#313244";
      sidebarRowActive = "#45475a";
      sidebarRowSelected = "#585b70";
      sidebarBorder = "#45475a";
      toolbar = "#181825";
      toolbarForeground = "#cdd6f4";
      toolbarBorder = "#45475a";
      toolbarControl = "#313244";
      toolbarControlForeground = "#cdd6f4";
      toolbarControlHover = "#45475a";
      # Terminal.
      terminalBackground = "#11111b";
      terminalForeground = "#cdd6f4";
      terminalCursor = "#cba6f7";
      terminalSelection = "#45475a";
      terminalScrollbar = "#45475a";
      terminalScrollbarHover = "#585b70";
    };
  };
  publishTheme = pkgs.writeShellScript "t3-code-theme" ''
    set -eu
    destination="$1"
    ${pkgs.coreutils}/bin/mkdir -p "$(dirname "$destination")"
    temporary=$(${pkgs.coreutils}/bin/mktemp "$destination.XXXXXX")
    trap '${pkgs.coreutils}/bin/rm -f "$temporary"' EXIT
    ${pkgs.coreutils}/bin/install -m 0644 ${theme} "$temporary"
    ${pkgs.coreutils}/bin/mv "$temporary" "$destination"
  '';
  serverConfig = mergeConfig {
    name = "t3-code";
    path = "${config.home.homeDirectory}/.t3/userdata/settings.json";
    settings = {
      addProjectBaseDirectory = "~/prog";
      compactIdleThreads = true;
      defaultAutoPull = true;
      defaultModelSelection = {
        instanceId = "claudeAgent";
        model = "claude-opus-5-5";
      };
      defaultThreadEnvMode = "worktree";
      # Clients adopt the published Catppuccin Mocha theme once and keep their
      # own later choice. Bump the timestamp to apply it again.
      defaultTheme = "catppuccin-mocha";
      defaultThemeSetAt = "2026-11-15T02:37:03.000Z";
      fallbackModelSelection = {
        instanceId = "codex";
        model = "gpt-6.2-sol";
        options = [
          {
            id = "reasoningEffort";
            value = "medium";
          }
          {
            id = "serviceTier";
            value = "default";
          }
        ];
      };
      favorites = [
        {
          model = piModel;
          provider = "pi";
        }
        {
          model = "gpt-6.3-astra";
          provider = "codex";
        }
        {
          model = "claude-sonnet-5-6";
          provider = "claudeAgent";
        }

        {
          model = "claude-opus-5-6";
          provider = "claudeAgent";
        }
        {
          model = "claude-fable-5-2";
          provider = "claudeAgent";
        }
      ];
      idleCompaction = "beforeCacheExpires";
      newWorktreesStartFromOrigin = true;
      projectSettingsFolded = true;
      # The forge allows rebase merges only, so every client rebases; this
      # declares the intent and covers other hosts and projects. See
      # docs/design/t3-code.md.
      pullRequestMergeMethod = "rebase";
      removeAgentCreditsOnMerge = true;
      reviewGuideModelSelection = {
        instanceId = "codex";
        model = "gpt-6.2-sol";
      };
      reviewGuidesEnabled = true;
      sidebarAutoSettleAfterDays = null;
      sourceControlWriterModelSelection = {
        instanceId = "pi";
        model = piModel;
      };
      textGenerationModelSelection = {
        instanceId = "pi";
        model = piModel;
      };
      providerModelPreferences = {
        pi = {
          hiddenModels = [
            "default"
            "deepseek/deepseek-v4-pro"
            "openai-codex/gpt-5.6-luna"
            "openai-codex/gpt-5.6-sol"
            "openai-codex/gpt-5.6-terra"
            "openai-codex/gpt-6-astra"
            "openai-codex/gpt-6-luna"
            "openai-codex/gpt-6-sol"
            "openai-codex/gpt-6.1-sol"
            "openai-codex/gpt-6.1-terra"
          ];
        };
      };
      # Let provider automatic review handle routine approval requests. The
      # `pi` launcher drops T3's per-call Pi bridge, which Auto would keep.
      # T3 has no per-provider or per-instance permission default.
      defaultRuntimeMode = "auto";
      enableAgentDeviceAccess = true;
      enableDeviceSupport = true;
      fastWorktreeCheckout = true;
      linkedEnvironmentsEnabled = true;
      offeredSourceControlProviders = {
        forgejo = true;
        github = true;
      };
      requireConnectDeviceApproval = true;
      sidebarAutoSettleOnMerge = false;
      storageCleanup = {
        # Remove worktrees whose pull request commits reached the remote
        # default branch, including squash and rebase merges while the
        # worktree still sits at the pull request's last commit.
        worktreeOnMerge = true;
        worktreeSettledAfterDays = 1;
        worktreeOnDelete = true;
        worktreeUnchanged = true;
      };
      providerInstances = {
        codex = {
          driver = "codex";
          config = {
            setupMode = "existing";
            binaryPath = "${codexLauncher}";
            # Supervised and custom-root turns still use legacy sandbox policies.
            # A :root deny prevents the macOS sandbox helper from starting there.
            launchArgs = "-c 'default_permissions=\"${codexProfile}\"'";
          };
        };
        claudeAgent = {
          driver = "claudeAgent";
          config = {
            binaryPath = "${config.home.homeDirectory}/.local/bin/claude";
            autoCompactWindow = "600000";
          };
        };
        opencode = {
          driver = "opencode";
          enabled = true;
          # The Safehouse launcher; see clients/opencode/opencode.nix.
          config.binaryPath = "${config.home.profileDirectory}/bin/opencode";
        };
        # Sign in from T3's Antigravity provider settings; see the launcher.
        antigravity = {
          enabled = true;
          driver = "antigravity";
          config.binaryPath = lib.getExe antigravityLauncher;
        };
        cursor = {
          displayName = "Cursor";
          driver = "cursor";
          enabled = false;
        };
        pi = {
          enabled = true;
          driver = "pi";
          config.binaryPath = "${config.home.profileDirectory}/bin/pi";
        };
      };
    };
  };
in
{
  programs.zsh.initContent =
    lib.mkIf (config.programs.zsh.enable && config.programs.zsh.enableCompletion)
      ''
        # Load completions from the desktop-installed launcher on first use.
        _t3_load_completion() {
          local completion
          if (( $+commands[t3] )) && completion=$(command t3 --completions zsh 2>/dev/null) &&
            [[ $completion == '#compdef t3'$'\n'* ]]; then
            eval "$completion"
            _t3 "$@"
          else
            _files
          fi
        }
        compdef _t3_load_completion t3
      '';

  home = {
    sessionVariables.T3CODE_TELEMETRY_ENABLED = "false";

    activation.t3CodeConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
      ''
        run ${publishTheme} ${lib.escapeShellArg themePath}
      ''
      + serverConfig
      + ''
        run ${mergeKeybindings} ${lib.escapeShellArg "${config.home.homeDirectory}/.t3/userdata/keybindings.json"}
      ''
    );

    activation.t3CodeClientConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
      name = "t3-code-client";
      path = "${config.home.homeDirectory}/.t3/userdata/client-settings.json";
      settings = {
        appearanceContrast = 100;
        boringSidebarEnabled = false;
        boringSidebarMultilineRows = true;
        browserAutoShowFloatingPreview = true;
        browserCustomSearchUrl = "";
        browserDefaultAppearance = "system";
        browserDefaultViewport._tag = "fill";
        browserDefaultZoomFactor = 1;
        notificationMode = "notifications-and-sound";
        inAppNotificationsEnabled = true;
        browserLinkTarget = "app";
        browserRecordingFrameRate = 30;
        browserRecordingShowKeyPresses = false;
        browserRecordingShowMousePresses = false;
        browserSearchEngine = "duckduckgo";
        chatWidth = "comfortable";
        composerRichTextEnabled = true;
        confirmQuit = "direct";
        confirmTerminalClose = true;
        confirmThreadArchive = false;
        confirmThreadDelete = true;
        confirmThreadUnpin = false;
        diffColorScheme = "red-green";
        diffFilesCollapsed = true;
        diffIgnoreWhitespace = true;
        diffLayout = "stacked";
        environmentIdentificationMode = "artwork";
        effortDisplay = "label";
        followUpBehavior = "steer";
        fontFamilyCode = "";
        fontFamilyComposer = "";
        fontFamilySans = "JetBrainsMonoNL Nerd Font";
        fontFamilyTerminal = "";
        fontSizeCode = 13;
        fontSizeInterface = 18;
        fontSizePrompt = 14;
        fontSizeTerminal = 12;
        fontSmoothing = true;
        glassOpacity = 80;
        htmlPreviewWidth = "chat";
        language = "en";
        loadBalancingEnabled = false;
        pullRequestMergeMethodOverrides = { };
        providerModelPreferences = { };
        mathRenderingEnabled = false;
        panelAnimationDurationMs = 0;
        persistComposerContextStrip = true;
        proactivePanelsEnabled = false;
        pullRequestLinksOpenInApp = false;
        screenReaderAnnouncements = "status";
        screenReaderWindowTitle = false;
        sendShortcut = "enter";
        showSkillsInSlashMenu = false;
        sideThreadOpenTarget = "panel";
        sidebarProjectGroupingMode = "repository";
        sidebarProjectSortOrder = "updated_at";
        sidebarThreadSortOrder = "updated_at";
        sidebarWorkingShelfEnabled = true;
        snapShotAnimations = true;
        snapShotEnabled = true;
        snapShotFlash = true;
        snapShotIncludeAccessibility = true;
        snapShotPlaySound = true;
        snapShotShortcut.kind = "both-shift-keys";
        snapShotSound = "soft-pop";
        speechPostProcessingPrompt = {
          customInstructions = "";
          mode = "default";
        };
        speechLanguage = "auto";
        speechRemoveFillerWords = true;
        speechSilenceFiltering = true;
        speechStreaming = true;
        speechTranslateToEnglish = false;
        threadDetailsItems = {
          openIn = true;
          context = true;
        };
        threadDetailsUsageEnabled = false;
        timestampFormat = "locale";
        toolCallVisibility = "showAll";
        voiceShortcutMode = "auto";
        wordWrap = true;
      };
    });
  };
}
