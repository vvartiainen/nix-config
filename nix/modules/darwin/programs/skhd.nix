{
  config,
  lib,
  pkgs,
  repoRoot,
  userName,
  ...
}:
let
  # Keep the bundle identity and signing certificate stable across updates.
  skhdApp = "/Applications/skhd.app";
  skhdBin = "/opt/skhd/bin/skhd";
  label = "org.nixos.skhd";
  homeDir = config.users.users.${userName}.home;
in
{
  nixpkgs.overlays = [
    (final: _prev: {
      skhd = final.callPackage ./skhd/skhd-package.nix { };
    })
  ];

  signedBinaries.skhd = {
    source = "${pkgs.skhd}/Applications/skhd.app";
    path = skhdApp;
    identifier = "com.jackielii.skhd";
    executable = "/Contents/MacOS/skhd";
  };

  environment.systemPath = lib.mkBefore [ (builtins.dirOf skhdBin) ];

  launchd.user.agents.skhd.serviceConfig = {
    # No shell wrapper: macOS may then ask for the shell's Accessibility permission.
    ProgramArguments = [ "${skhdApp}/Contents/MacOS/skhd" ];
    EnvironmentVariables.PATH =
      lib.replaceStrings [ "$HOME" "$USER" ] [ homeDir userName ]
        config.environment.systemPath;
    KeepAlive.PathState.${skhdBin} = true;
    ProcessType = "Interactive";
    # Without its Accessibility grant, skhd exits at once and prompts on every launch.
    ThrottleInterval = 60;
    StandardOutPath = "/tmp/skhd_${userName}.out.log";
    StandardErrorPath = "/tmp/skhd_${userName}.err.log";
  };

  system.activationScripts.extraActivation.text = ''
    /bin/mkdir -p ${builtins.dirOf skhdBin}
    /bin/ln -sfn ${skhdApp}/Contents/MacOS/skhd ${skhdBin}
  '';

  home-manager.users.${userName} =
    { config, lib, ... }:
    let
      inherit (import ../../../lib/link-dotfiles.nix { inherit lib config repoRoot; }) linkTree;
    in
    {
      xdg.configFile = linkTree "skhd";

      # skhd's hotloader can silently drop `.load`ed bindings mid-relink.
      # macOS may delete the PID file --reload needs; restarting recreates it.
      home.activation.reloadSkhd = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        if [ -x ${skhdBin} ] && /usr/bin/pgrep -x skhd >/dev/null; then
          if [ -f "/tmp/skhd_''${USER:-$(/usr/bin/id -un)}.pid" ]; then
            run ${skhdBin} --reload
          else
            run /bin/launchctl kickstart -k "gui/$(/usr/bin/id -u)/${label}"
          fi
        fi
      '';

      programs.zsh.shellAliases = {
        reloadskhd = ''launchctl kickstart -k gui/"$(id -u)"/${label}'';
      };
    };
}
