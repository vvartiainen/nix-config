{ config, pkgs, ... }:
let
  goPath = "${config.home.homeDirectory}/golang";
  goBin = "${goPath}/bin";
in
{
  programs.go = {
    enable = true;
    package = pkgs.go_1_27;
    telemetry.mode = "off";
    env = {
      GOPATH = goPath;
      GOBIN = goBin;
    };
  };

  home = {
    packages = with pkgs; [
      delve
      golangci-lint
      gopls
      go-tools
      gotools
    ];
    sessionVariablesExtra = ''
      export PATH="$PATH:${goBin}"
    '';
    sessionVariables.GOPATH = goPath;
  };
}
