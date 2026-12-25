{ lib, pkgs, ... }:
let
  inherit (import ../../../../../validation/agent-config-validation.nix { inherit pkgs; }) validator;
in
{
  home = {
    packages = [ validator ];

    extraBuilderCommands = ''
      ${lib.getExe validator} --home "$out/home-files"
    '';

    activation.agentConfigValidation =
      lib.hm.dag.entryAfter
        [
          "agentToolsCleanup"
          "claudeCodeConfig"
          "claudeDesktopConfig"
          "developerMcp"
          "codexMutableConfig"
          "githubCopilotCliSettings"
          "antigravityConfig"
          "rexAgentHooks"
          "agentHooks"
        ]
        ''
          run ${lib.getExe validator}
        '';
  };
}
