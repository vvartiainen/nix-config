{
  lib,
  pkgs,
  ...
}:
let
  cleanup = pkgs.writers.writePython3Bin "cleanup-agent-config" {
    flakeIgnore = [ "E501" ];
    libraries = [
      pkgs.python3Packages.json5
      pkgs.python3Packages.tomlkit
      (import ../../../../../validation/agent-config-validation.nix { inherit pkgs; })
    ];
  } ./cleanup-agent-config.py;
in
{
  home.packages = [ cleanup ];

  home.activation.agentToolsCleanup =
    lib.hm.dag.entryBetween
      [
        "linkGeneration"
        "claudeCodeConfig"
        "codexMutableConfig"
        "githubCopilotCliSettings"
        "antigravityConfig"
      ]
      [ "writeBoundary" ]
      ''
        run ${lib.getExe cleanup} --activation
      '';
}
