{ lib, pkgs, ... }:
{
  # Installed as betterleaks itself, so agents use the usual command name.
  home.packages = [
    (pkgs.writeShellApplication {
      name = "betterleaks";
      runtimeInputs = [ pkgs.coreutils ];
      text = ''
        BETTERLEAKS=${lib.escapeShellArg (lib.getExe pkgs.betterleaks)}
      ''
      + builtins.readFile ./betterleaks.sh;
    })
  ];
}
