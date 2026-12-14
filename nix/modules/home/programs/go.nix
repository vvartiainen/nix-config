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
    # Prefer the pinned tools when a previous go install left a copy behind.
    sessionVariablesExtra = ''
      export PATH="$PATH:${goBin}"
    '';
    sessionVariables.GOPATH = goPath;
  };
}
