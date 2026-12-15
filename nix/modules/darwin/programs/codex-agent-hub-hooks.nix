# Codex's Agent Hub hooks, from the system config instead of the agent-hub
# plugin. Codex treats hooks in /etc/codex/config.toml as managed: they run
# without the trust prompt that plugin hooks need again after every plugin
# change, and agents cannot edit this root-owned file. Uninstall the plugin
# from Codex on this Mac, or each event is reported twice; it stays in the
# marketplace for other machines. See docs/agents/config.md.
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
  # Only shell commands are recorded.
  bash = timeout: hook timeout // { matcher = "^Bash$"; };
in
{
  environment.etc."codex/config.toml".source =
    (pkgs.formats.toml { }).generate "codex-system-config.toml"
      {
        # The events of the agent-hub plugin's hooks/codex.json. Interrupt
        # marks the agent idle like Stop; Codex allows it at most 3 seconds.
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
