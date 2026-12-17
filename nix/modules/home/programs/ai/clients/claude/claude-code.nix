{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  claude = import ../../shared/claude-settings.nix { inherit lib pkgs; };
  # Keep Homebrew's release, but make config discovery independent of the
  # launching app's environment. Preserve explicit per-provider overrides.
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [[ ! -v CLAUDE_CONFIG_DIR ]]; then
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
    fi
    exec /opt/homebrew/bin/claude "$@"
  '';
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  forge = import ../../shared/forge { inherit config lib pkgs; };
  permissions = import ../../shared/permissions/default.nix { inherit lib config repoRoot; };
  inherit (permissions)
    commands
    dotfiles
    projects
    codeRoots
    paths
    caches
    state
    sandboxEnv
    ;

  commandString = lib.concatStringsSep " ";
  argv = map (lib.splitString " ");
  secretPatterns = paths.secretsUnder (codeRoots ++ paths.secretRoots) ++ paths.personalKeyPatterns;

  unsandboxedPrograms = [
    "gh"
    "fj"
  ];

  # Host Git reads use the agent token for Forgejo and SSH for other remotes.
  remoteReads = argv [
    "git fetch"
    "git pull"
    "git ls-remote"
  ];
  # Pushes ask, then run outside the sandbox with the host's SSH agent.
  hostGit = remoteReads ++ argv [ "git push" ];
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

  permissionSettings = {
    # Allow rules only matter outside the sandbox, so keep them for the
    # excluded programs and narrow host metadata calls. Broad runner allows
    # would let a retry outside the sandbox read denied paths without a prompt.
    allow =
      map (cmd: "Bash(${commandString cmd}:*)") (commands.hostReads ++ commands.apiReads)
      ++ map (cmd: "Bash(${commandString cmd})") (
        lib.filter (cmd: lib.elem (lib.head cmd) unsandboxedPrograms) commands.exact
      )
      ++ map (cmd: "Bash(${commandString cmd}:*)") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostInspection
      )
      ++ map (cmd: "Bash(${commandString cmd})") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostExact
      )
      ++ map (cmd: "Bash(${commandString cmd}:*)") remoteReads
      ++ lib.optionals (config.agentMcp.claudeOnlyServers ? agent-hub) (
        map (tool: "mcp__agent-hub__${tool}") forge.mcpReads
      )
      ++ [
        "Read(//nix/store/**)"
        # The sandbox allows every domain, so web research needs no prompt.
        "WebSearch"
        "WebFetch"
      ];
    # Ask wins over allow, so a `gh api` ask would also catch the GET reads.
    # Other `gh api` calls still ask: `gh` is excluded from the sandbox, and
    # an excluded command that no allow rule matches asks.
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
      ++ map (exe: "Bash(${exe} *)") commands.rexExecutables;
    deny =
      map (cmd: "Bash(${commandString cmd}:*)") commands.denied
      ++ map (pattern: "Bash(${pattern})") commands.deniedPatterns
      ++ [
        "Read(**/.env)"
        "Read(**/.env.*)"
        "Edit(**/.env)"
        "Edit(**/.env.*)"
        # The sandbox's denyWrite covers only shell commands; Edit and Write
        # follow these rules. `//` starts an absolute path.
        "Edit(**/.git/config)"
        "Edit(/${dotfiles}/**)"
      ]
      ++ lib.concatMap (path: [
        "Edit(**/${path})"
        "Edit(**/${path}/**)"
      ]) paths.projectHooks
      # The same in other checkouts, such as sibling worktrees.
      ++ lib.concatMap (
        root:
        lib.concatMap (path: [
          "Edit(/${root}/**/${path})"
          "Edit(/${root}/**/${path}/**)"
        ]) (paths.gitProtected ++ paths.projectHooks)
      ) codeRoots
      ++ map (path: "Read(~/${path})") paths.homeSecrets
      # `//` starts an absolute path.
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
    ];
    env =
      claude.settings.env
      // sandboxEnv
      // forge.hostEnv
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
      # Every other command runs sandboxed without a prompt. These run outside
      # it, through the normal permission flow:
      # - gh uses the host login and fj uses the agent login. Read-only
      #   allow rules run them without a prompt, deny rules still apply and
      #   everything else asks.
      # - Rex talks to the host terminal server, whose socket stays closed
      #   because it also accepts terminal input. Rex commands ask for approval.
      # - SSH remotes need the host's SSH agent, and the reviewed host
      #   commands in `hostReview` ask once and then run there.
      # Terraform and Go stay sandboxed. Upstream Go binaries, such as the one
      # behind Terraform's provider downloads, fail TLS there and need an
      # approved retry.
      excludedCommands =
        map (exe: "${exe} *") (unsandboxedPrograms ++ commands.rexExecutables)
        ++ lib.concatMap (cmd: [
          (commandString cmd)
          "${commandString cmd} *"
        ]) (hostGit ++ hostReview);
      # Would let Go tools reach trustd inside the sandbox, at the cost of a
      # possible exfiltration channel through it.
      enableWeakerNetworkIsolation = false;
      filesystem = {
        # Projects and worktrees, so commits in another repository's worktree
        # reach its Git metadata. Claude keeps the session repository's other
        # worktrees, hooks and config read-only regardless.
        # Claude sets TMPDIR to its own directory under /tmp; the per-user
        # temp directory is for tools that ignore it.
        allowWrite =
          caches.writePaths
          ++ caches.writeFiles
          ++ state.writePaths
          ++ codeRoots
          ++ paths.userTmp
          ++ paths.tmp;
        # Git config can run commands outside the sandbox. A leading `**/`
        # only matches under the working directory, so name each writable
        # root too; an absolute `**/` matches nested repositories.
        denyWrite =
          lib.concatMap (root: map (path: "${root}/${path}") (paths.gitProtected ++ paths.projectHooks)) (
            [ "**" ] ++ map (root: "${root}/**") codeRoots
          )
          # Linked live into the home directory, so a write changes what the
          # user's shell and desktop run on next start.
          ++ [ dotfiles ]
          # Read denies don't stop writes under a write grant, such as the
          # app caches inside ~/Library/Caches.
          ++ paths.denied;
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
        ]
        ++ paths.readable
        ++ caches.writePaths
        ++ caches.writeFiles
        ++ state.writePaths;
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
