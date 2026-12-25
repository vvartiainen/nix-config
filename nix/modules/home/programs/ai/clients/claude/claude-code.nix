{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  claude = import ./settings.nix { inherit lib pkgs; };
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [[ ! -v CLAUDE_CONFIG_DIR ]]; then
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
    fi
    exec /opt/homebrew/bin/claude "$@"
  '';
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
  forge = import ../../forge { inherit config lib pkgs; };
  permissions = import ../../permissions { inherit lib config repoRoot; };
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

  # These run outside the sandbox, so each must also be in `commands.review`.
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
  # A space before `*` is a word boundary, so each flag position needs a rule.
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
    # Allow rules skip the prompt outside the sandbox, so keep them narrow.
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
        "WebSearch"
        "WebFetch"
      ];
    # Ask beats sandbox auto-approval, so asking for all `gh api` would catch plain reads;
    # only writes, fields and bodies ask.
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
        # denyWrite covers only shell commands; Edit and Write need these. `//` is an absolute path.
        "Edit(**/.git/config)"
        "Edit(/${dotfiles}/**)"
      ]
      ++ lib.concatMap (
        root:
        lib.concatMap (path: [
          "Edit(/${root}/**/${path})"
          "Edit(/${root}/**/${path}/**)"
        ]) paths.gitProtected
      ) codeRoots
      # Claude also applies Read denies to sandboxed Git credential helpers.
      ++ map (path: "Read(~/${path})") (lib.remove ".local/share/agent-forge/**" paths.homeSecrets)
      ++ map (pattern: "Edit(/${pattern})") paths.personalEnvPatterns
      ++ map (pattern: "Read(/${pattern})") secretPatterns;
  };

  settings = claude.settings // {
    permissions = permissionSettings // {
      defaultMode = "acceptEdits";
    };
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
      // config.agentBrowser.clientEnv
      // {
        # nixpkgs' CLAUDE_CODE_CERT_STORE=system lacks Apple's roots on macOS.
        NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";
      };
    sandbox = {
      enabled = true;
      autoAllowBashIfSandboxed = true;
      # Rex's socket also accepts terminal input, so it stays closed and Rex runs outside.
      excludedCommands =
        map (exe: "${exe} *") commands.rexExecutables
        ++ lib.concatMap (cmd: [
          (commandString cmd)
          "${commandString cmd} *"
        ]) hostReview;
      # Reaches trustd for TLS checks. It is an exfiltration channel, acceptable only
      # while the sandbox allows every domain.
      enableWeakerNetworkIsolation = true;
      filesystem = {
        allowWrite = caches.writePaths ++ caches.writeFiles ++ codeRoots ++ paths.userTmp ++ paths.tmp;
        # A leading `**/` only matches under the working directory, so name each writable root.
        denyWrite =
          lib.concatMap (root: map (path: "${root}/${path}") paths.gitProtected) (
            [ "**" ] ++ map (root: "${root}/**") codeRoots
          )
          # Linked live into home: a write changes what the user's shell runs.
          ++ [ dotfiles ]
          # Read denies don't stop writes under a write grant.
          ++ paths.denied
          ++ paths.personalEnvPatterns;
        denyRead = [ config.home.homeDirectory ] ++ secretPatterns;
        allowRead = [
          projects
          "${config.programs.claude-code.configDir}/shell-snapshots"
          "${config.programs.claude-code.configDir}/session-env"
          "${config.home.homeDirectory}/Library/Application Support/go"
          "${config.programs.claude-code.configDir}/projects/*/*/tool-results/**/*"
        ]
        # Claude replaces a link with its target, leaving the link unreadable;
        # a glob is kept as written.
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
        # The daemon socket is safe only while the user is not a trusted nix user.
        allowUnixSockets = [
          paths.nixDaemonSocket
        ]
        ++ caches.socketDirs
        # Only Claude's TMPDIR: host daemons keep sockets elsewhere in /tmp.
        # 501 is the first macOS account.
        ++ [ "/private/tmp/claude-${toString (if config.home.uid != null then config.home.uid else 501)}" ]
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
    # Setting even the default directory also moves .claude.json inside it.
    sessionVariables.CLAUDE_CONFIG_DIR = config.programs.claude-code.configDir;

    activation.claudeCodeState = lib.hm.dag.entryBetween [ "agentToolsCleanup" ] [ "writeBoundary" ] ''
      claude_home=${lib.escapeShellArg config.home.homeDirectory}
      claude_dir=${lib.escapeShellArg config.programs.claude-code.configDir}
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

    packages = [
      (pkgs.writeTextDir "share/zsh/site-functions/_claude" (builtins.readFile ./claude-completion.zsh))
    ];

    file = {
      ".local/bin/claude".source = lib.getExe claudeLauncher;

      "${config.programs.claude-code.configDir}/themes/catppuccin-mocha.json".source =
        claude.catppuccinMocha;

      "${config.programs.claude-code.configDir}/keybindings.json".source = claude.keybindings;
    };

    activation.claudeCodeConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
      name = "claude-code-settings";
      schema = "claude";
      path = "${config.programs.claude-code.configDir}/settings.json";
      inherit settings;
    });
  };
}
