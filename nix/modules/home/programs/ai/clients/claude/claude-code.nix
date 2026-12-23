{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  instructions = import ../../instructions/instructions.nix { inherit agentModelsMarkdown; };
  claude = import ./settings.nix { inherit lib pkgs; };
  # Keep Homebrew's release, but make config discovery independent of the
  # launching app's environment. Preserve explicit per-provider overrides.
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [[ ! -v CLAUDE_CONFIG_DIR ]]; then
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
    fi
    exec /opt/homebrew/bin/claude "$@"
  '';
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  forge = import ../../forge { inherit config lib pkgs; };
  permissions = import ../../permissions/default.nix { inherit lib config repoRoot; };
  inherit (permissions)
    commands
    dotfiles
    projects
    codeRoots
    paths
    caches
    sandboxEnv
    ;

  commandString = lib.concatStringsSep " ";
  argv = map (lib.splitString " ");
  secretPatterns = paths.personalEnvPatterns ++ paths.personalKeyPatterns;

  # Reviewed commands that cannot work in the sandbox: they need the SSH
  # agent, root, the 1Password app, Launch Services or the Homebrew prefix.
  # Their review rules still ask, and an approved run goes to the host instead
  # of failing in the sandbox and asking again for an escape.
  hostReview = argv [
    "ssh"
    "scp"
    "rsync"
    "sudo"
    "doas"
    "brew"
    "op"
    "open"
    "osascript"
    "darwin-rebuild"
    "just bootstrap"
    "just rollback"
    "just rollback-to"
    "just switch"
  ];
  apiMethodChanges = lib.concatMap (
    cmd: map (flag: "Bash(${commandString cmd} * ${flag})") commands.apiMethodFlags
  ) commands.apiReads;
  # A space before `*` is a word boundary, so the flag needs a rule for each
  # position: first, and after other arguments.
  apiWrites = lib.concatMap (
    method:
    lib.concatMap
      (flag: [
        "Bash(gh api ${flag}${method}*)"
        "Bash(gh api * ${flag}${method}*)"
      ])
      [
        "-X "
        "-X"
        "--method "
        "--method="
      ]
  ) commands.apiWriteMethods;
  apiBodies = lib.concatMap (flag: [
    "Bash(gh api ${flag}*)"
    "Bash(gh api * ${flag}*)"
  ]) commands.apiBodyFlags;

  permissionSettings = {
    # Allow rules only matter outside the sandbox, so keep them for narrow
    # host metadata calls. `gh` and `fj` run sandboxed and need none. Broad
    # runner allows would let a retry outside the sandbox read denied paths
    # without a prompt.
    allow =
      map (cmd: "Bash(${commandString cmd}:*)") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostInspection
      )
      ++ map (cmd: "Bash(${commandString cmd})") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostExact
      )
      ++ lib.optionals (config.agentMcp.claudeOnlyServers ? agent-hub) (
        map (tool: "mcp__agent-hub__${tool}") forge.mcpReads
      )
      ++ [
        "Read(//nix/store/**)"
        # The sandbox allows every domain, so web research needs no prompt.
        "WebSearch"
        "WebFetch"
      ];
    # Ask wins over the sandbox's automatic approval, so a `gh api` ask would
    # also catch the plain reads. Calls that name a write method or send
    # fields or a body ask instead. That includes GET calls with `-f` fields,
    # because an allow rule cannot exempt them from an ask.
    ask =
      map (cmd: "Bash(${commandString cmd}:*)") (
        lib.filter (
          cmd:
          cmd != [
            "gh"
            "api"
          ]
        ) commands.review
      )
      ++ apiMethodChanges
      ++ apiWrites
      ++ apiBodies
      ++ map (pattern: "Bash(${pattern})") commands.reviewPatterns
      ++ map (exe: "Bash(${exe} *)") commands.rexExecutables;
    deny =
      map (cmd: "Bash(${commandString cmd}:*)") commands.denied
      ++ map (cmd: "Bash(${commandString cmd})") commands.deniedExact
      ++ map (pattern: "Bash(${pattern})") commands.deniedPatterns
      ++ [
        # The sandbox's denyWrite covers only shell commands; Edit and Write
        # follow these rules. `//` starts an absolute path.
        "Edit(**/.git/config)"
        "Edit(/${dotfiles}/**)"
      ]
      # The same in other checkouts, such as sibling worktrees.
      ++ lib.concatMap (
        root:
        lib.concatMap (path: [
          "Edit(/${root}/**/${path})"
          "Edit(/${root}/**/${path}/**)"
        ]) paths.gitProtected
      ) codeRoots
      # Claude also applies Read denies to sandboxed Git credential helpers.
      ++ map (path: "Read(~/${path})") (lib.remove ".local/share/agent-forge/**" paths.homeSecrets)
      # `//` starts an absolute path.
      ++ map (pattern: "Edit(/${pattern})") paths.personalEnvPatterns
      ++ map (pattern: "Read(/${pattern})") secretPatterns;
  };

  settings = claude.settings // {
    permissions = permissionSettings // {
      # Like Codex: workspace edits and sandboxed commands run without
      # prompts; ask rules and sandbox escapes still prompt.
      defaultMode = "acceptEdits";
    };
    # The classifier ignores autoMode in project settings.
    autoMode.environment = [
      "$defaults"
      "A personal macOS workstation managed by nix-darwin and Home Manager."
      "Nix eval, build and develop through the local Nix daemon, and fetches from cache.nixos.org and GitHub for flake inputs, are routine development work."
      "Git worktrees under ~/.t3/worktrees and checkouts under ~/prog are the user's own repositories."
      "Editing and testing agent hooks, permission modules, and running `just check` or `just test-hooks` in nix-config are routine development work."
    ];
    env =
      claude.settings.env
      // (forge.env sandboxEnv)
      # The sandbox cannot launch Chromium; Playwright Test and playwright-cli
      # use the sandboxed browser service.
      // config.agentBrowser.clientEnv
      // {
        # nixpkgs sets CLAUDE_CODE_CERT_STORE=system, which on macOS holds only
        # keychain certificates, not Apple's roots. Add the Nix bundle, which
        # follows cacert and nix-darwin distrust updates.
        NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";
      };
    sandbox = {
      enabled = true;
      # Not the default since 2.1.325: without it sandboxed Bash prompts too.
      autoAllowBashIfSandboxed = true;
      # Every other command runs sandboxed without a prompt, including Git,
      # gh and fj, which use the agent logins over HTTPS. These run outside
      # it, through the normal permission flow:
      # - Rex talks to the host terminal server, whose socket stays closed
      #   because it also accepts terminal input. Rex commands ask for approval.
      # - Reviewed host commands ask once.
      excludedCommands =
        map (exe: "${exe} *") commands.rexExecutables
        ++ lib.concatMap (cmd: [
          (commandString cmd)
          "${commandString cmd} *"
        ]) hostReview;
      # Lets tools that verify certificates through macOS, such as fj and
      # upstream Go binaries, reach trustd inside the sandbox. It is a
      # possible exfiltration channel, which adds nothing here because the
      # sandbox already allows every domain.
      enableWeakerNetworkIsolation = true;
      filesystem = {
        # Projects and worktrees, so commits in another repository's worktree
        # reach its Git metadata. Claude keeps the session repository's other
        # worktrees, hooks and config read-only regardless.
        # Claude sets TMPDIR to its own directory under /tmp; the per-user
        # temp directory is for tools that ignore it.
        allowWrite = caches.writePaths ++ caches.writeFiles ++ codeRoots ++ paths.userTmp ++ paths.tmp;
        # Git config can run commands outside the sandbox. A leading `**/`
        # only matches under the working directory, so name each writable
        # root too; an absolute `**/` matches nested repositories.
        denyWrite =
          lib.concatMap (root: map (path: "${root}/${path}") paths.gitProtected) (
            [ "**" ] ++ map (root: "${root}/**") codeRoots
          )
          # Linked live into the home directory, so a write changes what the
          # user's shell and desktop run on next start.
          ++ [ dotfiles ]
          # Read denies don't stop writes under a write grant, such as the
          # app caches inside ~/Library/Caches.
          ++ paths.denied
          ++ paths.personalEnvPatterns;
        # Like Codex, deny the home directory apart from the projects
        # directory, caches and tool paths. Claude applies nested and
        # credential denies after these grants, so the Read denies above
        # still win inside them.
        denyRead = [ config.home.homeDirectory ] ++ secretPatterns;
        allowRead = [
          # User settings can't name each project.
          projects
          # The Bash tool sources its shell snapshot from here.
          "${config.programs.claude-code.configDir}/shell-snapshots"
          "${config.programs.claude-code.configDir}/session-env"
          # Go's `go env -w` settings and telemetry mode (os.UserConfigDir).
          "${config.home.homeDirectory}/Library/Application Support/go"
          # Long tool output, which Claude saves here and then reads in parts.
          # `/**/*` because Claude matches a glob exactly, not as a subtree.
          "${config.programs.claude-code.configDir}/projects/*/*/tool-results/**/*"
        ]
        # Claude replaces a link into the projects directory with its target,
        # which leaves the link unreadable: npm then ran install scripts. It
        # keeps a glob as written, so bracket the last character.
        ++ map (
          path:
          let
            last = lib.stringLength path - 1;
          in
          "${lib.substring 0 last path}[${lib.substring last 1 path}]"
        ) paths.dotfileLinks
        ++ paths.readable
        ++ caches.writePaths
        ++ caches.writeFiles;
      };
      network = {
        allowedDomains = [ "*" ];
        allowLocalBinding = true;
        # Let sandboxed nix commands reach the daemon; the user is not a
        # trusted nix user, so builds run unprivileged as nixbld.
        allowUnixSockets = [
          paths.nixDaemonSocket
        ]
        ++ caches.socketDirs
        # Claude's own TMPDIR, where test servers put their sockets. Host
        # daemons keep theirs elsewhere in /tmp. Entries take no globs, so
        # name the user ID; 501 is the first macOS account.
        ++ [ "/private/tmp/claude-${toString (if config.home.uid != null then config.home.uid else 501)}" ]
        # playwright-cli's daemon sockets; the browser itself runs in the
        # agent browser service.
        ++ lib.optional config.agentBrowser.enable config.agentBrowser.socketsDir;
        # A reachable Rex server could start processes outside this sandbox.
        allowAllUnixSockets = false;
      };
    };
  };
in
{
  # Retired; kept so installs remove the old handlers.
  agentHooks.commandMarkers = [
    "nix-config-web-approve-claude"
    "nix-config-shell-review-claude"
    "nix-config-fetch-review-claude"
  ];

  programs.claude-code = {
    enable = true;
    package = claudeLauncher;
    configDir = "${config.home.homeDirectory}/.claude";
    context = instructions.text;
  };

  home = {
    # Explicitly setting even the default directory also moves .claude.json
    # inside it; Home Manager only exports this for non-default directories.
    sessionVariables.CLAUDE_CONFIG_DIR = config.programs.claude-code.configDir;

    activation.claudeCodeState = lib.hm.dag.entryBetween [ "agentToolsCleanup" ] [ "writeBoundary" ] ''
      claude_home=${lib.escapeShellArg config.home.homeDirectory}
      claude_dir=${lib.escapeShellArg config.programs.claude-code.configDir}
      # Preflight every destination before moving anything. Close Claude
      # before switching so an old process cannot recreate the legacy file.
      for source in "$claude_home"/.claude.json "$claude_home"/.claude.json.backup*; do
        [[ -e "$source" || -L "$source" ]] || continue
        target="$claude_dir/''${source##*/}"
        if [[ -e "$target" || -L "$target" ]]; then
          echo "Claude state migration: resolve $source and $target before switching." >&2
          exit 1
        fi
      done
      for source in "$claude_home"/.claude.json "$claude_home"/.claude.json.backup*; do
        [[ -e "$source" || -L "$source" ]] || continue
        run mkdir -p "$claude_dir"
        run mv -n "$source" "$claude_dir/''${source##*/}"
      done
    '';

    # claude ships no zsh completion; this one is derived from `--help` output.
    packages = [
      (pkgs.writeTextDir "share/zsh/site-functions/_claude" (builtins.readFile ./claude-completion.zsh))
    ];

    file = {
      ".local/bin/claude".source = lib.getExe claudeLauncher;

      "${config.programs.claude-code.configDir}/themes/catppuccin-mocha.json".source =
        claude.catppuccinMocha;

      "${config.programs.claude-code.configDir}/keybindings.json".source = claude.keybindings;
    };

    # Claude Code persists /config changes here, so merge defaults into a
    # regular file instead of using the Home Manager settings symlink.
    activation.claudeCodeConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
      name = "claude-code-settings";
      schema = "claude";
      path = "${config.programs.claude-code.configDir}/settings.json";
      inherit settings;
    });
  };
}
