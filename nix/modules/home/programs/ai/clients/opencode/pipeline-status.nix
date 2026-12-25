{ pkgs, ... }:
{
  xdg.configFile."opencode/plugins/nix-config-pipeline-status.js".source =
    pkgs.replaceVars ./pipeline-status.js
      {
        python = "${pkgs.python3}/bin/python3";
        script = ../../hooks/pipeline-status.py;
      };
}
