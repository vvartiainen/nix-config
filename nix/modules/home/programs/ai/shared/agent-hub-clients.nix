# Agent Hub client wiring shared by the Mac and the agent VM: the skill
# links, the Antigravity hooks and each client's own reporter (the
# marketplace plugin for Claude Code and Codex, Pi's extension and the
# OpenCode plugin).
let
  skillNames = [
    ".agents/skills/agent-hub"
    ".claude/skills/agent-hub"
  ];
in
rec {
  # The marketplace plugin that carries the Claude Code and Codex hooks.
  plugin = "agent-hub";

  # Codex and Pi share .agents/skills; Claude uses its own directory. The
  # skill comes from the same flake input as the binary, so it always
  # describes the installed agentctl. Pi discovers ~/.agents/skills on its
  # own; Claude uses .claude/skills.
  skillFiles =
    source:
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value.source = source;
      }) skillNames
    );

  # `root` is the marketplace's plugins directory. Pi has no hook commands,
  # so the agent-hub plugin ships an extension that reports to Agent Hub.
  piExtension = root: "${root}/agent-hub/pi/agent-hub.ts";

  # OpenCode loads the plugin from the plugins directory beside the user's.
  opencodePlugin = ../clients/opencode/agent-hub.js;

  # Antigravity has no plugin to carry these hooks, and no session end event:
  # its sessions end when the hub prunes them. Only shell commands are
  # recorded.
  antigravityHooks =
    agentctl:
    let
      hook = timeout: {
        hooks = [
          {
            type = "command";
            command = "${agentctl} hook antigravity";
            inherit timeout;
          }
        ];
      };
      command = timeout: hook timeout // { matcher = "run_command"; };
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
