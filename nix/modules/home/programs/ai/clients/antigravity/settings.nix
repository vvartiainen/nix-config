# Antigravity CLI settings derived from the shared policy, for the CLI's own
# settings.json and for the profile T3 Code runs `agy acp` from.
# Rule forms follow https://antigravity.google/docs/permissions (CLI tab):
# `action(target)` in allow, ask and deny lists, deny > ask > allow.
{
  lib,
  pkgs,
  config,
  repoRoot,
}:
let
  permissions = import ../../shared/permissions/default.nix { inherit lib config repoRoot; };
  forge = import ../../shared/forge { inherit config lib pkgs; };
  inherit (permissions)
    commands
    dotfiles
    codeRoots
    paths
    caches
    state
    ;

  t3Profiles = "${config.home.homeDirectory}/.t3/userdata/providers/antigravity";
  commandString = lib.concatStringsSep " ";
  command = cmd: "command(${commandString cmd})";
  hostProgram =
    cmd:
    lib.elem (lib.head cmd) [
      "gh"
      "fj"
    ];

  # `command(prefix)` matches whole words; `regex:` targets are anchored
  # regular expressions. The shared patterns use `*` for any text, so a
  # pattern with `*` becomes a regex and one without stays a prefix.
  # Unverified against the binary: whether a regex `.*` spans several words.
  deniedPattern =
    pattern:
    if lib.hasInfix "*" pattern then
      "command(regex:${lib.concatStringsSep ".*" (map lib.escapeRegex (lib.splitString "*" pattern))})"
    else
      "command(${pattern})";

  rules = {
    # A command allow rule runs the command outside the sandbox without a
    # prompt, so keep these to the host reads Claude allows as well.
    allow =
      map command (
        commands.hostReads
        ++ lib.filter hostProgram commands.exact
        ++ lib.filter (cmd: lib.head cmd != "rex") (commands.hostInspection ++ commands.hostExact)
        ++ map (lib.splitString " ") [
          "git fetch"
          "git pull"
          "git ls-remote"
        ]
      )
      ++ lib.optionals (config.programs.mcp.servers ? agent-hub) (
        map (tool: "mcp(agent-hub/${tool})") forge.mcpReads
      )
      # Granted read_file paths are mounted read-only in the sandbox and
      # write_file paths read-write.
      ++ map (path: "read_file(${path})") (
        lib.unique (paths.readonly ++ paths.runtime ++ paths.readable ++ paths.knownHosts)
      )
      ++ map (path: "write_file(${path})") (
        lib.unique (codeRoots ++ caches.writePaths ++ caches.writeFiles ++ state.writePaths ++ paths.tmp)
      )
      # Granted domains form the sandbox's outbound allowlist; `*` matches any
      # domain, like the other clients' open network.
      ++ [ "read_url(*)" ];
    # `gh api` stays here, so its GET reads ask too, as in Codex and Copilot.
    ask = map command commands.review ++ map (exe: "command(${exe})") commands.rexExecutables;
    deny =
      map command commands.denied
      ++ map deniedPattern commands.deniedPatterns
      # Denying a read also denies the write. T3 runs Antigravity from its
      # profile there, with the skills, plans and artifacts the agent's own
      # file tools read and write, so that profile stays open to this client.
      ++ map (path: "read_file(${path})") (lib.filter (path: path != t3Profiles) paths.denied)
      # Relative targets resolve against the workspace roots. Nested
      # repositories and other checkouts cannot be named; see
      # docs/agents/permissions.md.
      ++ [
        "read_file(.env)"
        "write_file(${dotfiles})"
      ]
      ++ map (path: "write_file(${path})") (paths.gitProtected ++ paths.projectHooks);
  };
in
{
  inherit rules;

  # Keys applied in every Antigravity profile, including T3's, where T3 sets
  # the mode per session.
  sandbox = {
    enableTerminalSandbox = true;
    permissions = rules;
  };

  # Like Claude and Codex: workspace edits and sandboxed commands run without
  # prompts; ask rules and commands outside the sandbox still prompt.
  cli = {
    agentMode = "accept-edits";
    toolPermission = "proceed-in-sandbox";
  };

  # https://antigravity.google/docs/mcp: `command` for stdio servers and
  # `serverUrl` for Streamable HTTP; `disabled` keeps a server configured.
  mcpServers = lib.mapAttrs (
    _: server:
    lib.hm.mcp.transformMcpServer {
      inherit server;
      exclude = [
        "enabled"
        "type"
        "url"
      ];
    }
    // lib.optionalAttrs ((server.url or null) != null) { serverUrl = server.url; }
    // lib.optionalAttrs (lib.hm.mcp.resolveEnabled server == false) { disabled = true; }
  ) config.programs.mcp.servers;
}
