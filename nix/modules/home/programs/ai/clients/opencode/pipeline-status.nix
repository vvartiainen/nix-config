# The pipeline-status hook as an OpenCode plugin, for the Mac and the agent VM.
# OpenCode loads plugins from this directory beside the user's own.
{ pkgs, ... }:
{
  xdg.configFile."opencode/plugins/nix-config-pipeline-status.js".source =
    pkgs.replaceVars ./pipeline-status.js
      {
        python = "${pkgs.python3}/bin/python3";
        script = ../../hooks/pipeline-status.py;
      };
}
