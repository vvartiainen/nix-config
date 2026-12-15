{
  lib,
  pkgs,
  config,
  osConfig ? { },
  ...
}:
let
  home = config.home.homeDirectory;
  inherit
    (import ../agent-transcripts/commands.nix {
      inherit lib pkgs home;
      inherit (config) xdg;
      localHostName = "/usr/sbin/scutil --get LocalHostName 2>/dev/null || hostname -s";
      probeHost = "/usr/bin/nc -z -G 5 -w 5";
      # Apple's ssh is exempt from the Local Network privacy restriction that
      # affects unsigned binaries such as Nix's openssh in launchd jobs.
      sshProgram = "/usr/bin/ssh";
      # The darwin module defines this option only when the VM is enabled.
      agentVm = osConfig ? agentVm;
    })
    archive
    upload
    ;
in
{
  home.packages = [
    archive
    upload
  ];

  launchd.agents.agent-transcripts-archive = {
    enable = true;
    config = {
      ProgramArguments = [ (lib.getExe archive) ];
      RunAtLoad = true;
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      StandardErrorPath = "${home}/Library/Logs/agent-transcripts-archive.log";
    };
  };

  launchd.agents.agent-transcripts-upload = {
    enable = true;
    config = {
      ProgramArguments = [ (lib.getExe upload) ];
      RunAtLoad = true;
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      StandardOutPath = "${home}/Library/Logs/agent-transcripts-upload.log";
      StandardErrorPath = "${home}/Library/Logs/agent-transcripts-upload.log";
    };
  };
}
