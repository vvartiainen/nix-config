{
  lib,
  pkgs,
  config,
  ...
}:
let
  home = config.home.homeDirectory;
  inherit
    (import ./agent-transcripts/commands.nix {
      inherit lib pkgs home;
      inherit (config) xdg;
      localHostName = "/usr/sbin/scutil --get LocalHostName 2>/dev/null || hostname -s";
      probeHost = "/usr/bin/nc -z -G 5 -w 5";
      # Apple's ssh is exempt from the Local Network privacy restriction that
      # affects unsigned binaries such as Nix's openssh in launchd jobs.
      sshProgram = "/usr/bin/ssh";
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

  launchd.agents =
    let
      agent = name: package: extraConfig: {
        enable = true;
        config = {
          ProgramArguments = [ (lib.getExe package) ];
          RunAtLoad = true;
          StartInterval = 3600;
          ProcessType = "Background";
          LowPriorityIO = true;
          StandardErrorPath = "${home}/Library/Logs/${name}.log";
        }
        // extraConfig;
      };
    in
    {
      agent-transcripts-archive = agent "agent-transcripts-archive" archive { };
      agent-transcripts-upload = agent "agent-transcripts-upload" upload {
        StandardOutPath = "${home}/Library/Logs/agent-transcripts-upload.log";
      };
    };
}
