# Root-owned managed hooks: no trust prompt, and agents cannot edit them.
# Uninstall the agent-hub plugin from Codex on this Mac, or events are reported twice.
{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  agentctl =
    lib.getExe' inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default
      "agentctl";
  hook = timeout: {
    hooks = [
      {
        type = "command";
        command = "${agentctl} hook codex";
        inherit timeout;
      }
    ];
  };
  bash = timeout: hook timeout // { matcher = "^Bash$"; };
in
{
  environment.etc."codex/config.toml".source =
    (pkgs.formats.toml { }).generate "codex-system-config.toml"
      {
        # Codex allows Interrupt hooks at most 3 seconds.
        hooks = {
          SessionStart = [ (hook 10) ];
          SessionEnd = [ (hook 3) ];
          UserPromptSubmit = [ (hook 5) ];
          Stop = [ (hook 5) ];
          Interrupt = [ (hook 3) ];
          PreToolUse = [ (bash 5) ];
          PostToolUse = [ (bash 5) ];
        };
      };
}
