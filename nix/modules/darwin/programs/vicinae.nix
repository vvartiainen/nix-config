{ userName, ... }:
{
  # Cask, not the Nix build, whose Qt launcher breaks macOS permission checks.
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

        # Stops a login item starting a second server. macOS ignores XDG_STATE_HOME here.
        ".local/state/vicinae/login-item-registered" = {
          text = "";
          force = true;
        };
      };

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
