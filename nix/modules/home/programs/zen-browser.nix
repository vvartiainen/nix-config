{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  zen = config.programs.zen-browser;
  extensionSettings = "${zen.profilesPath}/${zen.profiles.default.path}/extension-settings.json";
  customKeys = "${zen.profilesPath}/${zen.profiles.default.path}/customKeys.json";

  # Not the flake's keyboardShortcuts: Zen 1.24+ deletes that file and uses customKeys.json.
  # "control" is Ctrl, "accel" is Cmd; an empty entry clears a key.
  keys = {
    key_fullZoomReset = {
      modifiers = "accel,alt";
      key = "0";
    };
    "zen-workspace-backward" = {
      modifiers = "control,shift";
      key = "H";
    };
    "zen-workspace-forward" = {
      modifiers = "control,shift";
      key = "L";
    };
    "zen-new-little-window" = { };
  };

  # "MacCtrl" is the Control key; "Ctrl" means Cmd on macOS.
  extensionShortcuts = {
    "addon@darkreader.org".addSite = "MacCtrl+Shift+D";
  };

  tabShortcuts = pkgs.runCommand "zen-tab-shortcuts.xpi" { nativeBuildInputs = [ pkgs.zip ]; } ''
    cd ${../../../../dotfiles/zen/tab-shortcuts}
    zip -X "$out" manifest.json background.js api.js schema.json
  '';

  mergeConfig = import ../../../lib/merge-config.nix { inherit lib pkgs config; };
in
{
  imports = [
    inputs.zen-browser.homeModules.beta
  ];

  programs.zen-browser = {
    enable = true;

    activationFragments.default = [
      {
        requiresLock = true;
        skipSubject = "extension shortcuts";
        text = ''
          if [ -d "$(dirname "${extensionSettings}")" ]; then
            ${mergeConfig {
              name = "zen-extension-shortcuts";
              path = extensionSettings;
              initial.version = 3;
              settings.commands = lib.concatMapAttrs (
                id:
                lib.mapAttrs (
                  _: shortcut: {
                    precedenceList = [
                      {
                        inherit id;
                        installDate = 0;
                        value = { inherit shortcut; };
                        enabled = true;
                      }
                    ];
                  }
                )
              ) extensionShortcuts;
            }}
          fi
        '';
      }
      {
        requiresLock = true;
        skipSubject = "keyboard shortcuts";
        text = ''
          keys_file="${customKeys}"
          if [ -d "$(dirname "$keys_file")" ]; then
            keys_current='{}'
            if [ -s "$keys_file" ]; then keys_current=$(cat "$keys_file"); fi
            if ! echo "$keys_current" \
              | ${lib.getExe pkgs.jq} --argjson keys ${lib.escapeShellArg (builtins.toJSON keys)} '. + $keys' \
              > "$keys_file.tmp"; then
              echo "zen-browser: could not update $keys_file" >&2
              rm -f "$keys_file.tmp"
            else
              mv "$keys_file.tmp" "$keys_file"
            fi
          fi
        '';
      }
      {
        requiresLock = true;
        skipSubject = "external link routing";
        text = mergeConfig {
          name = "zen-space-routing";
          path = "${zen.profilesPath}/${zen.profiles.default.path}/zen-space-routing.jsonlz4";
          format = "jsonlz4";
          initial.routes = [ ];
          settings.defaultRouteExternal = "most-recent-space";
        };
      }
    ];

    policies = {
      ExtensionSettings =
        builtins.mapAttrs
          (_: slug: {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
            installation_mode = "force_installed";
          })
          {
            "uBlock0@raymondhill.net" = "ublock-origin";
            "addon@darkreader.org" = "darkreader";
            "{d634138d-c276-4fc8-924b-40a0ea21d284}" = "1password-x-password-manager";
            "idcac-pub@guus.ninja" = "istilldontcareaboutcookies";
            "{d7742d87-e61d-4b78-b8a1-b469842139fa}" = "vimium-ff";
            "sponsorBlocker@ajay.app" = "sponsorblock";
            "open_in_iina_firefox@iina.io" = "open-in-iina-x";
          }
        // {
          "tab-shortcuts@nix-config.local" = {
            install_url = "file://${tabShortcuts}";
            installation_mode = "force_installed";
          };
        };

      # Tracking protection breaks Outlook Web's sign-in.
      EnableTrackingProtection.Exceptions = [
        "https://outlook.office.com"
        "https://outlook.cloud.microsoft"
      ];

      # Cookie protection breaks the Microsoft SSO login.
      Cookies.Allow = [
        "https://login.microsoftonline.com"
        "https://login.live.com"
        "https://outlook.office.com"
        "https://outlook.cloud.microsoft"
        "https://office.com"
      ];
    };

    profiles.default = {
      id = 0;
      isDefault = true;

      presets.catppuccin = {
        enable = true;
        flavor = "Mocha";
        accent = "Mauve";
      };

      settings = {
        "browser.ctrlTab.sortByRecentlyUsed" = false;
        "browser.translations.automaticallyPopup" = false;
        # Needed by the unsigned local XPI and its WebExtension Experiment.
        "xpinstall.signatures.required" = false;
        "extensions.experiments.enabled" = true;
        "zen.tabs.ctrl-tab.ignore-essential-tabs" = true;
        # SketchyBar counts the stand-in as a window.
        "zen.widget.macos.activation-stand-in" = false;
      };

      containersForce = true;
      containers = {
        "Personal" = {
          id = 1;
          color = "turquoise";
          icon = "fingerprint";
        };
      };

      pins = {
        "Gmail" = {
          url = "https://mail.google.com/";
          position = 100;
          isEssential = true;
          container = 1;
        };
        "Google Calendar" = {
          url = "https://calendar.google.com/";
          position = 200;
          isEssential = true;
          container = 1;
        };
        "Helsingin Sanomat" = {
          url = "https://www.hs.fi/";
          position = 300;
          isEssential = true;
          container = 1;
        };
        "YouTube" = {
          url = "https://www.youtube.com/";
          position = 400;
          isEssential = true;
          container = 1;
        };
      };

      spaces = {
        "Home" = {
          position = 1000;
          icon = "🏠";
          container = 1;
          theme.rotation = -45;
        };
        "Programming" = {
          position = 2000;
          icon = "💻";
          container = 1;
        };
        "Misc" = {
          position = 3000;
          icon = "📦";
          container = 1;
        };
        "Temporary" = {
          position = 4000;
          icon = "⏳";
          container = 1;
        };
      };
    };
  };
}
