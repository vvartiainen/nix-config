{
  skillFiles = source: {
    ".agents/skills/agent-hub".source = source;
    ".claude/skills/agent-hub".source = source;
  };

  # `root` is the marketplace's plugins directory.
  piExtension = root: "${root}/agent-hub/pi/agent-hub.ts";
  opencodePlugin = root: "${root}/agent-hub/opencode/agent-hub.js";

  # Copilot denies a command whose hook fails, hence `|| true`.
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

  # Antigravity rejects the whole file unless only tool events nest handlers under a matcher.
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

  commandMarkers = [
    "/bin/agentctl prime --format claude-hook"
    "/bin/agentctl agent end --claude-hook"
    "/bin/agentctl agent activity working --claude-hook"
    "/bin/agentctl agent activity idle --claude-hook"
    "/bin/agentctl hook antigravity"
  ];
}
