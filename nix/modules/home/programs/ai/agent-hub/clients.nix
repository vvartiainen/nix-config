# Agent Hub reporting and skill links.
{
  # Use the skill from the same flake input as agentctl.
  skillFiles = source: {
    ".agents/skills/agent-hub".source = source;
    ".claude/skills/agent-hub".source = source;
  };

  # `root` is the marketplace's plugins directory. Pi and OpenCode have no
  # hook commands, so the agent-hub plugin ships an extension and a plugin
  # that report to Agent Hub.
  piExtension = root: "${root}/agent-hub/pi/agent-hub.ts";
  opencodePlugin = root: "${root}/agent-hub/opencode/agent-hub.js";

  # The events of the agent-hub plugin's hooks/copilot.json. Copilot runs
  # hooks inside its sandbox, so they report through a host socket. It denies
  # a command whose hook fails, hence `|| true`.
  copilotHooks =
    socket:
    let
      hook = timeout: {
        hooks = [
          {
            type = "command";
            command = "/usr/bin/nc -U '${socket}' || true";
            inherit timeout;
          }
        ];
      };
      bash = hook 5 // {
        matcher = "Bash";
      };
    in
    {
      SessionStart = [ (hook 10) ];
      SessionEnd = [ (hook 5) ];
      UserPromptSubmit = [ (hook 5) ];
      Stop = [ (hook 5) ];
      PreToolUse = [ bash ];
      PostToolUse = [ bash ];
    };

  # Antigravity has no plugin to carry these hooks, and no session end event:
  # its sessions end when the hub prunes them. Only shell commands are
  # recorded. Tool events nest handlers under a matcher; the others list them
  # directly, and Antigravity rejects the whole file otherwise.
  antigravityHooks =
    agentctl:
    let
      hook = timeout: {
        type = "command";
        command = "${agentctl} hook antigravity";
        inherit timeout;
      };
      command = timeout: {
        matcher = "run_command";
        hooks = [ (hook timeout) ];
      };
    in
    {
      SessionStart = [ (hook 5) ];
      PreInvocation = [ (hook 3) ];
      Stop = [ (hook 3) ];
      PreToolUse = [ (command 3) ];
      PostToolUse = [ (command 3) ];
    };

  # Handlers that earlier versions installed in the global client configs.
  commandMarkers = [
    "/bin/agentctl prime --format claude-hook"
    "/bin/agentctl agent end --claude-hook"
    "/bin/agentctl agent activity working --claude-hook"
    "/bin/agentctl agent activity idle --claude-hook"
    # Antigravity's hooks.
    "/bin/agentctl hook antigravity"
  ];
}
