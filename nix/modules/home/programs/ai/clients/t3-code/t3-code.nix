{
  lib,
  pkgs,
  config,
  ...
}:
let
  jsonFormat = pkgs.formats.json { };
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  codexLauncher = pkgs.writeShellScript "t3-codex" ''
    set -eu
    # T3's per-turn workspaceWrite policy drops the named profile's cache
    # writes. Use the per-user temp directory already writable in that policy.
    TMPDIR="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)"
    export TMPDIR
    cache_dir="''${TMPDIR%/}/t3-codex-cache"
    (umask 077; /bin/mkdir -p "$cache_dir")

    # Reuse downloaded modules offline via Go's file proxy. Go writes its
    # own module and checksum database caches under the temporary GOPATH.
    default_go_path=${
      lib.escapeShellArg (config.programs.go.env.GOPATH or "${config.home.homeDirectory}/go")
    }
    go_path="''${GOPATH:-$default_go_path}"
    module_cache="''${GOMODCACHE:-''${go_path%%:*}/pkg/mod}"
    export GOPROXY="file://$module_cache/cache/download,''${GOPROXY:-https://proxy.golang.org,direct}"
    export GOPATH="$cache_dir/go"
    export GOMODCACHE="$GOPATH/pkg/mod"
    export GOCACHE="$cache_dir/go-build"
    export NPM_CONFIG_CACHE="$cache_dir/npm"
    export CARGO_HOME="$cache_dir/cargo"
    export XDG_CACHE_HOME="$cache_dir/xdg"
    # Staticcheck uses Library/Caches on macOS even with XDG_CACHE_HOME set.
    export STATICCHECK_CACHE="$XDG_CACHE_HOME/staticcheck"
    export pnpm_config_store_dir="$cache_dir/pnpm"
    export MISE_STATE_DIR="$cache_dir/mise-state"

    # Keep these values when Codex snapshots the login shell or applies its
    # configured shell environment. Hooks also inherit the exported values.
    cache_args=()
    for name in GOPROXY GOPATH GOMODCACHE GOCACHE NPM_CONFIG_CACHE CARGO_HOME \
      XDG_CACHE_HOME STATICCHECK_CACHE pnpm_config_store_dir MISE_STATE_DIR; do
      cache_args+=(-c "shell_environment_policy.set.$name=''${!name}")
    done
    exec /opt/homebrew/bin/codex "''${cache_args[@]}" "$@"
  '';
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
          model = "deepseek/deepseek-flash";
          provider = "pi";
        }
        {
          model = "gpt-6.2-sol";
          provider = "codex";
        }
        {
          model = "gpt-6.3-astra";
          provider = "codex";
        }
        {
          model = "claude-opus-5-5";
          provider = "claudeAgent";
        }
        {
          model = "claude-fable-5-2";
          provider = "claudeAgent";
        }
        {
          model = "claude-sonnet-5-5";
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
        model = "deepseek/deepseek-flash";
      };
      textGenerationModelSelection = {
        instanceId = "pi";
        model = "deepseek/deepseek-flash";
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
            # T3's legacy sandbox overrides abort macOS shells under profiles
            # with a `:root` deny (T3 issue #16458), so T3 uses the Codex
            # module's `t3-workspace` profile, which extends `:workspace`.
            # The normal CLI keeps its `workspace-only` profile.
            launchArgs = "-c 'default_permissions=\"t3-workspace\"'";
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
          enabled = false;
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
    # Home Manager's XDG module otherwise resets the launcher's cache in zsh.
    sessionVariables.XDG_CACHE_HOME = lib.mkForce "\${XDG_CACHE_HOME:-${config.xdg.cacheHome}}";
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
        snapShotEnabled = false;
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
