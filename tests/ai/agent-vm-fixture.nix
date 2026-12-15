# The agent VM's home configuration, evaluated for the Mac so the tests can
# build and apply its generated files without a Linux builder. Only the
# Linux-only services are off; the files the tests read do not depend on the
# platform beyond package paths.
agentVmHome:
let
  inherit
    (agentVmHome {
      system = "aarch64-darwin";
      modules = [
        (
          { lib, ... }:
          {
            services.rex.enable = lib.mkForce false;
            targets.genericLinux.enable = lib.mkForce false;
          }
        )
      ];
    })
    config
    ;
  activation = builtins.mapAttrs (_: entry: entry.data) config.home.activation;
in
{
  inherit (config.home) homeDirectory;
  # Instruction files by home-relative path.
  instructions = builtins.mapAttrs (name: _: config.home.file.${name}.text) (
    builtins.removeAttrs config.home.file (
      builtins.filter (name: builtins.match ".*(AGENTS|CLAUDE)\\.md" name == null) (
        builtins.attrNames config.home.file
      )
    )
  );
  # Shell code that sets the proxy and its placeholders.
  sessionVariables = config.home.sessionVariablesExtra;
  activation = {
    inherit (activation)
      agentHooks
      claudeCodeSettings
      codexConfig
      piSettings
      piWebSearch
      ;
  };
}
