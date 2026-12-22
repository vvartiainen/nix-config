{
  config,
  lib,
  userName,
  ...
}:
let
  homeDir = config.users.users.${userName}.home;
  cacheHome = config.home-manager.users.${userName}.xdg.cacheHome;

  # Parameters are character code, virtual key code and modifier mask.
  hotkey = enabled: character: keyCode: modifiers: {
    inherit enabled;
    value = {
      type = "standard";
      parameters = [
        character
        keyCode
        modifiers
      ];
    };
  };

  # Caches, toolchains, VM disks and game installs that can be rebuilt or
  # downloaded again.
  timeMachineExcludedPaths = [
    "/var/lib/linux-builder"
    "/var/lib/rosetta-builder"
    cacheHome
    "${homeDir}/.config/colima/_lima"
    "${homeDir}/.npm"
    "${homeDir}/.rustup"
    "${homeDir}/.local/share/aube/store"
    "${homeDir}/.local/share/containers/podman/machine"
    "${homeDir}/.local/share/cursor-agent/versions"
    "${homeDir}/.local/share/mise"
    "${homeDir}/.local/share/nvim"
    "${homeDir}/.local/share/pnpm/store"
    "${homeDir}/go/pkg/mod"
    "${homeDir}/golang/pkg"
    "${homeDir}/Library/Application Support/Steam/steamapps"
    "${homeDir}/Library/Developer"
    "${homeDir}/Library/pnpm/store"
  ];
in
{
  system.activationScripts.postActivation.text = lib.mkAfter ''
    # nix-darwin has no Time Machine options. The store can be rebuilt from this
    # flake, so keep its volume out of backups too. A failure only warns, so it
    # never stops activation.
    if ! /usr/bin/tmutil isexcluded /nix | /usr/bin/grep -q '^\[Excluded\]'; then
      /usr/bin/tmutil addexclusion -v /nix \
        || echo "warning: failed to exclude /nix from Time Machine" >&2
    fi

    # -p excludes the path itself, so the exclusion survives the directory
    # being deleted and recreated. Paths that don't exist yet are skipped
    # until a later activation.
    for path in ${lib.escapeShellArgs timeMachineExcludedPaths}; do
      if [[ -e "$path" ]] \
        && ! /usr/bin/tmutil isexcluded "$path" | /usr/bin/grep -q '^\[Excluded\]'; then
        /usr/bin/tmutil addexclusion -p "$path" \
          || echo "warning: failed to exclude $path from Time Machine" >&2
      fi
    done
  '';

  security.pam.services.sudo_local = {
    enable = true;
    touchIdAuth = true;
    # Lets Touch ID work for sudo inside tmux.
    reattach = true;
  };

  system = {
    primaryUser = userName;

    activationScripts.preActivation.text = lib.mkBefore ''
      /usr/bin/chflags hidden /nix
    '';

    keyboard = {
      enableKeyMapping = true;
      remapCapsLockToControl = true;
    };

    defaults = {
      hitoolbox.AppleFnUsageType = "Show Emoji & Symbols";

      dock = {
        autohide = true;
        launchanim = false;
        mineffect = "scale";
        minimize-to-application = true;
        mru-spaces = false;
        show-recents = false;
        showAppExposeGestureEnabled = false;
        showLaunchpadGestureEnabled = false;
        showMissionControlGestureEnabled = true;
        static-only = true;
        tilesize = 60;
        wvous-br-corner = 14; # Quick Note
      };

      finder = {
        _FXShowPosixPathInTitle = true;
        AppleShowAllExtensions = false;
        AppleShowAllFiles = true;
        FXDefaultSearchScope = "SCcf"; # search the current folder
        FXEnableExtensionChangeWarning = false;
        FXPreferredViewStyle = "icnv";
        FXRemoveOldTrashItems = true;
        QuitMenuItem = true;
        ShowExternalHardDrivesOnDesktop = false;
        ShowHardDrivesOnDesktop = false;
        ShowMountedServersOnDesktop = true;
        ShowPathbar = true;
        ShowRemovableMediaOnDesktop = true;
        ShowStatusBar = true;
        _FXSortFoldersFirst = true;
      };

      trackpad = {
        Clicking = false;
        Dragging = false;
        DragLock = false;
        TrackpadMomentumScroll = true;
        TrackpadPinch = true;
        TrackpadRightClick = true;
        TrackpadRotate = true;
        TrackpadThreeFingerDrag = false;
      };

      WindowManager = {
        AppWindowGroupingBehavior = true;
        AutoHide = false;
        EnableStandardClickToShowDesktop = false;
        EnableTiledWindowMargins = false;
        EnableTilingByEdgeDrag = false;
        EnableTopTilingByEdgeDrag = false;
        EnableTilingOptionAccelerator = false;
        GloballyEnabled = false; # Stage Manager
        HideDesktop = true;
        StageManagerHideWidgets = true;
        StandardHideDesktopIcons = false;
        StandardHideWidgets = true;
      };

      screencapture = {
        location = "~/Desktop";
        save-selections = false;
        target = "clipboard";
        type = "png";
      };

      universalaccess.reduceMotion = false;

      ".GlobalPreferences"."com.apple.mouse.scaling" = 1.0;

      NSGlobalDomain = {
        "com.apple.swipescrolldirection" = false;
        "com.apple.sound.beep.feedback" = 0;
        "com.apple.springing.delay" = 0.5;
        "com.apple.springing.enabled" = true;
        "com.apple.trackpad.forceClick" = true;
        "com.apple.trackpad.scaling" = 0.8;

        "com.apple.keyboard.fnState" = false;
        AppleInterfaceStyle = "Dark";
        AppleKeyboardUIMode = 3; # preserve current Tab/Shift-Tab keyboard navigation
        ApplePressAndHoldEnabled = false;
        AppleShowAllExtensions = true;
        AppleShowScrollBars = "Automatic";
        AppleSpacesSwitchOnActivate = true;

        InitialKeyRepeat = 15; # normal minimum is 15 (225 ms), maximum is 120 (1800 ms)
        KeyRepeat = 2; # normal minimum is 2 (30 ms), maximum is 120 (1800 ms)

        NSAutomaticCapitalizationEnabled = false;
        NSAutomaticDashSubstitutionEnabled = false;
        NSAutomaticInlinePredictionEnabled = false;
        NSAutomaticPeriodSubstitutionEnabled = false;
        NSAutomaticQuoteSubstitutionEnabled = false;
        NSAutomaticSpellingCorrectionEnabled = false;
        NSNavPanelExpandedStateForSaveMode = true;
        NSNavPanelExpandedStateForSaveMode2 = true;
        _HIHideMenuBar = true;
      };

      CustomUserPreferences = {
        # Spotlight adds entries 64/65 through Nix's attribute-set merging.
        "com.apple.symbolichotkeys".AppleSymbolicHotKeys =
          lib.genAttrs (map toString (lib.range 15 26)) (_: {
            enabled = false;
          })
          // lib.genAttrs [
            "164"
            "175"
            "215"
            "216"
            "217"
            "218"
            "219"
            "222"
            "225"
            "226"
            "227"
            "228"
            "229"
            "230"
            "231"
            "232"
          ] (_: hotkey false 65535 65535 0)
          // {
            "59" = hotkey false 65535 96 9437184;
            # Input-source switching stays off so Ctrl+Space stays free.
            "60" = hotkey false 32 49 262144;
            "61" = hotkey false 32 49 786432;
            "79" = hotkey true 65535 123 8650752;
            "80" = hotkey true 65535 123 8781824;
            "81" = hotkey true 65535 124 8650752;
            "82" = hotkey true 65535 124 8781824;
            "118" = hotkey true 65535 18 262144;
            "119" = hotkey true 65535 19 262144;
            "120" = hotkey true 65535 20 262144;
            "121" = hotkey true 65535 21 262144;
            "162" = hotkey false 65535 96 9961472;
            "190" = hotkey false 113 12 8388608;
          };
        NSGlobalDomain = {
          WebKitDeveloperExtras = true;
        };
        "com.apple.AppleMultitouchTrackpad" = {
          # nix-darwin's trackpad options write to both trackpad domains.
          ActuateDetents = true;
          FirstClickThreshold = 1;
          ForceSuppressed = false;
          SecondClickThreshold = 1;
          TrackpadCornerSecondaryClick = 0;
          TrackpadFourFingerHorizSwipeGesture = 2;
          TrackpadFourFingerPinchGesture = 2;
          TrackpadFourFingerVertSwipeGesture = 2;
          TrackpadThreeFingerHorizSwipeGesture = 2;
          TrackpadThreeFingerTapGesture = 0;
          TrackpadThreeFingerVertSwipeGesture = 2;
          TrackpadTwoFingerDoubleTapGesture = false;
          TrackpadTwoFingerFromRightEdgeSwipeGesture = 3;
        };
        "com.apple.desktopservices" = {
          DSDontWriteNetworkStores = true;
          DSDontWriteUSBStores = true;
        };
        "com.apple.screensaver" = {
          askForPassword = 1;
          askForPasswordDelay = 0;
        };
        "com.apple.AdLib" = {
          allowApplePersonalizedAdvertising = false;
        };
        "com.apple.ImageCapture".disableHotPlug = true; # Do not open Photos when plugging in device
      };

      loginwindow = {
        GuestEnabled = false;
        SHOWFULLNAME = false;
      };
    };
  };
}
