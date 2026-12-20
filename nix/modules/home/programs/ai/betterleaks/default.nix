{ lib, pkgs, ... }:
{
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
