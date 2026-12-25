{ userName, ... }:
{
  # The Homebrew build is properly signed, so macOS privacy permissions match
  # the running server and survive updates. The Nix build's Qt launcher breaks
  # permission checks.
  homebrew.casks = [ "vicinae" ];

  home-manager.users.${userName} =
    { lib, pkgs, ... }:
    let
      dotfiles = ../../../../dotfiles/vicinae;
      buildExtension =
        src:
        let
          manifest = builtins.fromJSON (builtins.readFile (src + "/package.json"));
          entries = map (command: "src/${command.name}.tsx") manifest.commands;
        in
        pkgs.runCommandLocal "vicinae-${manifest.name}" { } ''
          cd ${src}
          # Vicinae supplies React and its API at runtime, as in vici build.
          ${pkgs.esbuild}/bin/esbuild ${lib.escapeShellArgs entries} \
            --bundle --platform=node --format=cjs --jsx=automatic \
            --external:react --external:@vicinae/api --outdir="$out"
          cp -R package.json assets "$out/"
        '';
      settings = (pkgs.formats.json { }).generate "vicinae-settings.json" {
        "$schema" = "https://vicinae.com/schemas/config.json";
        close_on_focus_loss = true;
        keybinding = "emacs";
        providers.macos-settings.enabled = true;
        tray.enabled = false;
        # Cmd+Space: Qt maps "control" to Cmd on macOS.
        global_shortcuts.toggle = "control+SPACE";
        font.normal = {
          family = "JetBrainsMono Nerd Font";
          size = 13;
        };
        theme.dark.name = "catppuccin-mocha";
        telemetry.system_info = false;
        launcher_window = {
          compact_mode.enabled = true;
          material = "auto";
        };
        # The timeout is ignored while pop_to_root_on_close is true.
        pop_to_root_on_close = false;
        pop_to_root_timeout = 10;
      };
      overrides = toString settings;
    in
    {
      xdg.dataFile = {
        "vicinae/extensions/local-ai".source = buildExtension (dotfiles + "/ai");
        "vicinae/extensions/kitty-worktrees".source = buildExtension (dotfiles + "/kitty");
      }
      // lib.mapAttrs' (
        name: _: lib.nameValuePair "vicinae/scripts/${name}" { source = dotfiles + "/scripts/${name}"; }
      ) (builtins.readDir (dotfiles + "/scripts"));

      home.file = {
        ".local/libexec/vicinae-ai.sh".source = dotfiles + "/ai.sh";

        # Vicinae registers itself as a login item unless this marker exists. That
        # would start a second server beside the launchd agent, and the two steal
        # keyboard focus from each other. The path ignores XDG_STATE_HOME on macOS.
        ".local/state/vicinae/login-item-registered" = {
          text = "";
          force = true;
        };
      };

      # Declared settings take precedence over the writable settings.json.
      home.sessionVariables.VICINAE_OVERRIDES = overrides;

      # Start the app bundle's CLI directly so permissions belong to Vicinae.
      launchd.agents.vicinae = {
        enable = true;
        config = {
          ProgramArguments = [
            "/Applications/Vicinae.app/Contents/MacOS/vicinae-cli"
            "server"
          ];
          EnvironmentVariables.VICINAE_OVERRIDES = overrides;
          RunAtLoad = true;
          KeepAlive = {
            Crashed = true;
            SuccessfulExit = false;
          };
          ProcessType = "Interactive";
        };
      };
    };
}
