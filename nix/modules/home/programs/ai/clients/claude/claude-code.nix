{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  jsonFormat = pkgs.formats.json { };
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  agentSkills = import ../../shared/skills/pi-skills.nix { inherit config; };
  # Keep Homebrew's release, but make config discovery independent of the
  # launching app's environment. Preserve explicit per-provider overrides.
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [[ ! -v CLAUDE_CONFIG_DIR ]]; then
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
    fi
    exec /opt/homebrew/bin/claude "$@"
  '';
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  permissions = import ../../shared/permissions/default.nix { inherit lib config; };
  dotfiles = (import ../../../../link-dotfiles.nix { inherit lib config repoRoot; }).root;
  inherit (permissions)
    commands
    paths
    caches
    state
    sandboxEnv
    ;

  commandString = lib.concatStringsSep " ";
  argv = map (lib.splitString " ");
  # The directory that holds this checkout and its sibling repositories.
  projects = builtins.dirOf repoRoot;
  secretPatterns = paths.secretsUnder ([ projects ] ++ paths.secretRoots);

  # Forge CLIs, which always run outside the sandbox; see
  # sandbox.excludedCommands.
  unsandboxedPrograms = [
    "gh"
    "fj"
  ];

  # Fetches, pulls and remote ref listings run outside the sandbox without a
  # prompt.
  remoteReads = argv [
    "git fetch"
    "git pull"
    "git ls-remote"
  ];
  # Pushes ask, then run outside the sandbox with the host's SSH agent.
  hostGit = remoteReads ++ argv [ "git push" ];
  # Their review rules still ask. The sandbox has no SSH agent, so an approved
  # run goes to the host instead of failing and asking again for an escape.
  hostSsh = argv [
    "ssh"
    "scp"
    "rsync"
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
      ++ [ "Read(//nix/store/**)" ];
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
      ++ map (path: "Read(~/${path})") paths.homeSecrets
      ++ map (pattern: "Read(${pattern})") paths.secretFiles
      # The relative patterns above only match under the working directory.
      # `//` starts an absolute path.
      ++ map (pattern: "Read(/${pattern})") secretPatterns;
  };

  statusLine = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.jq
    ];
    text = builtins.readFile ./claude-statusline.sh;
  };

  catppuccinMocha = jsonFormat.generate "claude-code-catppuccin-mocha.json" {
    name = "Catppuccin Mocha";
    base = "dark";
    overrides = {
      claude = "#cba6f7";
      claudeShimmer = "#f5c2e7";
      text = "#cdd6f4";
      inverseText = "#1e1e2e";
      inactive = "#7f849c";
      inactiveShimmer = "#9399b2";
      subtle = "#585b70";
      suggestion = "#b4befe";
      permission = "#89b4fa";
      permissionShimmer = "#b4befe";
      remember = "#f9e2af";
      success = "#a6e3a1";
      error = "#f38ba8";
      warning = "#fab387";
      warningShimmer = "#f9e2af";
      merged = "#cba6f7";
      promptBorder = "#6c7086";
      promptBorderShimmer = "#9399b2";
      planMode = "#94e2d5";
      autoAccept = "#f5c2e7";
      bashBorder = "#f38ba8";
      ide = "#74c7ec";
      fastMode = "#f9e2af";
      fastModeShimmer = "#f5e0dc";
      diffAdded = "#394545";
      diffRemoved = "#493446";
      diffAddedDimmed = "#2c323a";
      diffRemovedDimmed = "#33293a";
      diffAddedWord = "#4e6356";
      diffRemovedWord = "#694459";
      userMessageBackground = "#313244";
      userMessageBackgroundHover = "#45475a";
      bashMessageBackgroundColor = "#313244";
      memoryBackgroundColor = "#313244";
      selectionBg = "#45475a";
      rate_limit_fill = "#cba6f7";
      rate_limit_empty = "#45475a";
      briefLabelYou = "#89b4fa";
      briefLabelClaude = "#cba6f7";
      red_FOR_SUBAGENTS_ONLY = "#f38ba8";
      blue_FOR_SUBAGENTS_ONLY = "#89b4fa";
      green_FOR_SUBAGENTS_ONLY = "#a6e3a1";
      yellow_FOR_SUBAGENTS_ONLY = "#f9e2af";
      purple_FOR_SUBAGENTS_ONLY = "#cba6f7";
      orange_FOR_SUBAGENTS_ONLY = "#fab387";
      pink_FOR_SUBAGENTS_ONLY = "#f5c2e7";
      cyan_FOR_SUBAGENTS_ONLY = "#89dceb";
    };
  };

  # Approve web research from a hook rather than WebFetch allow rules, which
  # would also open those domains to sandboxed Bash. Deny rules still apply.
  webApprove = pkgs.writeShellScript "nix-config-web-approve-claude" ''
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"Web search and page reads are pre-approved."}}'
  '';

  # Deny `pytest | tail` and similar pipelines unless they keep the check's
  # exit status; see the script for the rule.
  pipelineStatus = pkgs.writeShellScript "nix-config-pipeline-status-claude" ''
    exec ${pkgs.python3}/bin/python3 -I ${../../hooks/pipeline-status.py}
  '';

  settings = {
    "$schema" = "https://json.schemastore.org/claude-code-settings.json";
    model = "opus";
    effortLevel = "medium";
    autoMemoryEnabled = false;
    theme = "custom:catppuccin-mocha";
    statusLine = {
      type = "command";
      command = lib.getExe statusLine;
    };
    attribution = {
      commit = "";
      pr = "";
    };
    # Sessions are deleted after 30 days by default. Keep a year locally;
    # agent-transcripts.nix archives them for longer-term analysis.
    cleanupPeriodDays = 365;
    # The default, kept here so a /config toggle is reset on switch.
    autoCompactEnabled = true;
    # Start EnterWorktree and `claude --worktree` checkouts from local HEAD,
    # like codex-worktree, rather than origin's default branch.
    worktree.baseRef = "head";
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
    env = sandboxEnv // {
      # nixpkgs sets CLAUDE_CODE_CERT_STORE=system, which on macOS holds only
      # keychain certificates, not Apple's roots. Add the Nix bundle, which
      # follows cacert and nix-darwin distrust updates.
      NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";
      # Compact at 80% of the auto-compact window, like the other CLIs.
      CLAUDE_AUTOCOMPACT_PCT_OVERRIDE = "80";
      # Experimental: Claude writes JavaScript that calls its tools. Each call
      # still goes through deny/ask rules, PreToolUse hooks and the sandbox.
      # Interactive terminal sessions only; SDK hosts such as T3 Code ignore it.
      CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "1";
    };
    disableClaudeAiConnectors = true;
    # Manage private marketplace skills/plugins in the CLI. Nothing syncs from
    # claude.ai. Keep the named bundled skills available through `/` only.
    syncClaudeAiPlugins = false;
    syncClaudeAiSkills = false;
    skillOverrides = lib.genAttrs [
      "artifact-capabilities"
      "artifact-diagramming"
      "batch"
      "claude-api"
      "claude-approvals"
      "claude-in-chrome"
      "code-review"
      "dataviz"
      "debug"
      "design"
      "design-sync"
      "doctor"
      "fewer-permission-prompts"
      "init"
      "keybindings-help"
      "loop"
      "plugin-authoring"
      "run"
      "run-skill-generator"
      "schedule"
      "security-review"
      "ship"
      "simplify"
      "slides"
      "steward"
      "update-config"
      "verify"
      "whiteboard"
      "workflow-authoring"
    ] (_: "user-invocable-only");
    sandbox = {
      enabled = true;
      # Not the default since 2.1.325: without it sandboxed Bash prompts too.
      autoAllowBashIfSandboxed = true;
      # Every other command runs sandboxed without a prompt. These run outside
      # it, through the normal permission flow:
      # - gh and fj need the user's token and their forge APIs. Read-only
      #   allow rules run them without a prompt, deny rules still apply and
      #   everything else asks.
      # - Rex talks to the host terminal server, whose socket stays closed
      #   because it also accepts terminal input. Rex commands ask for approval.
      # - SSH remotes and SSH clients need the host's SSH agent.
      # Terraform and Go stay sandboxed. Upstream Go binaries, such as the one
      # behind Terraform's provider downloads, fail TLS there and need an
      # approved retry.
      excludedCommands =
        map (exe: "${exe} *") (unsandboxedPrograms ++ commands.rexExecutables)
        ++ lib.concatMap (cmd: [
          (commandString cmd)
          "${commandString cmd} *"
        ]) (hostGit ++ hostSsh);
      # Would let Go tools reach trustd inside the sandbox, at the cost of a
      # possible exfiltration channel through it.
      enableWeakerNetworkIsolation = false;
      filesystem = {
        # Projects and worktrees, so commits in another repository's worktree
        # reach its Git metadata. Claude keeps the session repository's other
        # worktrees, hooks and config read-only regardless.
        allowWrite =
          caches.writePaths
          ++ caches.writeFiles
          ++ state.writePaths
          ++ [ projects ]
          ++ paths.worktreeRoots
          ++ paths.tmp;
        # Git config can run commands outside the sandbox. A leading `**/`
        # only matches under the working directory, so name each writable
        # root too; an absolute `**/` matches nested repositories.
        denyWrite =
          lib.concatMap (root: map (path: "${root}/${path}") paths.gitProtected) (
            [ "**" ] ++ map (root: "${root}/**") ([ projects ] ++ paths.worktreeRoots)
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
          # The ville-skills checkout, at the same unversioned path Pi reads,
          # so an orchestrator can hand any worker dev-workflow files that
          # resolve. Read-only: no write grant covers it. It holds the same
          # public files as the plugin cache that `paths.readable` grants.
          agentSkills.root
        ]
        ++ paths.readable
        ++ caches.writePaths
        ++ caches.writeFiles
        ++ state.writePaths;
      };
      network = {
        # Ordinary internet access, like Codex and Pi. Credential denies keep
        # secrets unreadable; readable data can reach any host.
        allowedDomains = [ "*" ];
        # Dev servers listen on local ports, like in Codex and Pi.
        allowLocalBinding = true;
        # Let sandboxed nix commands reach the daemon; the user is not a
        # trusted nix user, so builds run unprivileged as nixbld.
        allowUnixSockets = [ paths.nixDaemonSocket ] ++ caches.socketDirs;
        # A reachable Rex server could start processes outside this sandbox.
        allowAllUnixSockets = false;
      };
    };
  };
in
{
  agentHooks = {
    commandMarkers = [
      "nix-config-web-approve-claude"
      "nix-config-pipeline-status-claude"
      # Retired; kept so installs remove the old handlers.
      "nix-config-shell-review-claude"
      "nix-config-fetch-review-claude"
    ];
    claude.PreToolUse = [
      {
        matcher = "WebSearch|WebFetch";
        hooks = [
          {
            type = "command";
            command = "${webApprove}";
          }
        ];
      }
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${pipelineStatus}";
            timeout = 5;
          }
        ];
      }
    ];
  };

  programs.claude-code = {
    enable = true;
    # The launcher delegates to the claude-code@latest Homebrew cask.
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
      # Stable path for GUI provider settings and shell command discovery.
      ".local/bin/claude".source = lib.getExe claudeLauncher;

      "${config.programs.claude-code.configDir}/themes/catppuccin-mocha.json".source = catppuccinMocha;

      "${config.programs.claude-code.configDir}/keybindings.json".source =
        jsonFormat.generate "claude-code-keybindings.json"
          {
            "$schema" = "https://www.schemastore.org/claude-code-keybindings.json";
            bindings = [
              {
                context = "Chat";
                bindings = {
                  "alt+a" = "command:tasks";
                  "alt+t" = "command:effort";
                  "alt+y" = "command:copy";
                };
              }
              # Navigation belongs to UI contexts; keep prompt editing non-modal.
              {
                context = "Select";
                bindings = {
                  j = "select:next";
                  k = "select:previous";
                  "g g" = "select:first";
                  "shift+g" = "select:last";
                };
              }
              {
                context = "Confirmation";
                bindings = {
                  j = "confirm:next";
                  k = "confirm:previous";
                };
              }
              {
                context = "Tabs";
                bindings = {
                  h = "tabs:previous";
                  l = "tabs:next";
                };
              }
              {
                context = "ModelPicker";
                bindings = {
                  h = "modelPicker:decreaseEffort";
                  l = "modelPicker:increaseEffort";
                };
              }
              {
                context = "EffortSlider";
                bindings = {
                  h = "effortSlider:decreaseEffort";
                  l = "effortSlider:increaseEffort";
                };
              }
              {
                context = "Footer";
                bindings = {
                  h = "footer:previous";
                  j = "footer:down";
                  k = "footer:up";
                  l = "footer:next";
                };
              }
              {
                context = "Attachments";
                bindings = {
                  h = "attachments:previous";
                  l = "attachments:next";
                };
              }
            ];
          };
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
