{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  jsonFormat = pkgs.formats.json { };
  # Keep Homebrew's release, but make config discovery independent of the
  # launching app's environment. Preserve explicit per-provider overrides.
  claudeLauncher = pkgs.writeShellScriptBin "claude" ''
    if [[ ! -v CLAUDE_CONFIG_DIR ]]; then
      export CLAUDE_CONFIG_DIR=${lib.escapeShellArg config.programs.claude-code.configDir}
    fi
    exec /opt/homebrew/bin/claude "$@"
  '';
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  permissions = import ../../shared/permissions.nix { inherit lib config; };
  inherit (permissions)
    commands
    paths
    network
    caches
    ;

  commandString = lib.concatStringsSep " ";

  # Programs in sandbox.excludedCommands always run outside the sandbox;
  # every other command runs inside it without a prompt.
  unsandboxedPrograms = [
    "gh"
    "fj"
    # Fixed scratch lock output; allow via shared inspection rules.
    "flake-update-preview"
    "agent-git"
    # Need fj's keychain token and the 1Password app; both stay reviewed.
    "fj-edit-body"
    "op-item-from-secret"
  ];

  # Fetches from configured remotes run outside the sandbox without a prompt;
  # the fetch hook and shared review patterns still ask for other forms.
  review = lib.filter (cmd: !(lib.elem cmd commands.fetch)) commands.review;

  permissionSettings = {
    # Allow rules only matter outside the sandbox, so keep them for the
    # excluded programs and narrow host metadata calls. Broad runner allows
    # would let a retry outside the
    # sandbox, e.g. a read under a denied home path, run without a prompt.
    allow =
      map (cmd: "Bash(${commandString cmd}:*)") (
        lib.filter (cmd: lib.elem (lib.head cmd) unsandboxedPrograms) commands.inspection
      )
      ++ map (cmd: "Bash(${commandString cmd})") (
        lib.filter (cmd: lib.elem (lib.head cmd) unsandboxedPrograms) commands.exact
      )
      ++ map (cmd: "Bash(${commandString cmd}:*)") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostInspection
      )
      ++ map (cmd: "Bash(${commandString cmd})") (
        lib.filter (cmd: lib.head cmd != "rex") commands.hostExact
      )
      ++ map (cmd: "Bash(${commandString cmd}:*)") (commands.fetch ++ commands.gitMaintenance)
      # Keep the no-argument scheduled invocation explicit too.
      ++ [
        "Bash(flake-update-preview)"
        "Read(//nix/store/**)"
      ]
      # WebFetch allows also widen the Bash sandbox's network allowlist.
      ++ map (domain: "WebFetch(domain:${domain})") network.sandbox
      # Projects list these in .mcp.json (`ct agents sync`).
      ++ map (name: "mcp__${name}__*") permissions.mcpServers;
    ask =
      map (cmd: "Bash(${commandString cmd}:*)") review
      ++ map (pattern: "Bash(${pattern})") commands.fetchReviewPatterns
      ++ map (exe: "Bash(${exe} *)") commands.rexExecutables;
    deny =
      map (cmd: "Bash(${commandString cmd}:*)") commands.denied
      ++ map (pattern: "Bash(${pattern})") commands.deniedPatterns
      ++ [
        "Read(**/.env)"
        "Read(**/.env.*)"
        "Edit(**/.env)"
        "Edit(**/.env.*)"
      ]
      ++ map (path: "Read(~/${path})") paths.homeSecrets
      ++ map (pattern: "Read(${pattern})") paths.secretFiles;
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

  shellPolicy = pkgs.writeText "claude-shell-policy.json" (
    builtins.toJSON (commands // { inherit review; })
  );
  shellReview = pkgs.writeShellScript "nix-config-shell-review-claude" ''
    exec ${pkgs.python3}/bin/python3 ${../../shared/shell-review.py} claude ${shellPolicy}
  '';
  fetchReview = pkgs.writeShellScript "nix-config-fetch-review-claude" ''
    exec ${pkgs.python3}/bin/python3 ${./fetch-review.py} ${pkgs.git}/bin/git
  '';
  # Approve web research from a hook rather than WebFetch allow rules, which
  # would also open those domains to sandboxed Bash. Deny rules still apply.
  webApprove = pkgs.writeShellScript "nix-config-web-approve-claude" ''
    printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"Web search and page reads are pre-approved."}}'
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
    permissions = permissionSettings // {
      # Like Codex: workspace edits and sandboxed commands run without
      # prompts; ask rules and sandbox escapes still prompt.
      defaultMode = "acceptEdits";
    };
    env = caches.env // {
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
    # MCP servers come from the projects (`ct agents`), not claude.ai.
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
      # gh and fj need the user's token and their forge APIs, both outside
      # the sandbox, so they run through the normal permission flow: read-only
      # allow rules run without prompting, deny rules still apply, everything
      # else asks. Terraform and Go run sandboxed; upstream Go binaries such
      # as Terraform's provider downloads still fail TLS there and need an
      # approved retry.
      # Rex delegates to the host terminal server. Excluding it only selects
      # unsandboxed execution; the explicit ask rules above require approval.
      # Git fetches and pushes need the SSH agent, which the sandbox blocks.
      # Pushes keep their ask rule and shell-review hook, and force forms stay
      # denied; excluding them only skips a sandboxed attempt that cannot work.
      excludedCommands =
        map (exe: "${exe} *") (unsandboxedPrograms ++ commands.rexExecutables)
        ++ [ "flake-update-preview" ]
        ++ lib.concatMap (cmd: [
          (commandString cmd)
          "${commandString cmd} *"
        ]) (commands.fetch ++ [ [ "git" "push" ] ]);
      # Would let Go tools reach trustd inside the sandbox, at the cost of a
      # possible exfiltration channel through it.
      enableWeakerNetworkIsolation = false;
      filesystem = {
        allowWrite = caches.writePaths ++ paths.tmp;
        # Git hooks and config run outside the sandbox.
        denyWrite = map (path: "**/${path}") paths.gitProtected;
        # Like Codex, deny the home directory apart from the projects
        # directory and the tool paths. Sandboxed commands can hand what they
        # read to Nix daemon builds, which have network access. Claude applies
        # nested and credential denies after these grants, so the Read
        # denies above still win inside them.
        denyRead = [ config.home.homeDirectory ];
        allowRead =
          [
            # User settings can't name each project, so allow the directory
            # that holds this checkout and its sibling repositories.
            (builtins.dirOf repoRoot)
            # The Bash tool sources its shell snapshot from here.
            "${config.programs.claude-code.configDir}/shell-snapshots"
            "${config.programs.claude-code.configDir}/session-env"
            # Go's `go env -w` settings and telemetry mode (os.UserConfigDir).
            "${config.home.homeDirectory}/Library/Application Support/go"
          ]
          ++ paths.readable;
      };
      network = {
        allowedDomains = network.sandbox;
        allowLocalBinding = false;
        # Other hosts prompt instead of failing (auto mode still refuses them
        # unless the command declares the host).
        strictAllowlist = false;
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
      "nix-config-shell-review-claude"
      "nix-config-web-approve-claude"
      "nix-config-fetch-review-claude"
    ];
    claude.PreToolUse = [
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${shellReview}";
          }
          {
            type = "command";
            command = "${fetchReview}";
            onFailure = "block";
          }
        ];
      }
      {
        matcher = "WebSearch|WebFetch";
        hooks = [
          {
            type = "command";
            command = "${webApprove}";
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
    # Global ~/.claude/CLAUDE.md; repo instructions add to or narrow these.
    context = ''
      # Global instructions

      - Never add trailers to git commit messages or PR descriptions, such as
        Co-Authored-By or Claude-Session.
      - In Bash commands, avoid shell variables, `$(...)` and backticks: Claude
        Code can't check them against permission rules and prompts. Use literal
        absolute paths and split dependent steps into separate tool calls.
      - For temporary files, use literal paths under `/tmp` instead of
        `$TMPDIR`; `/tmp` is writable in the sandbox.
      - Run `gh`, `fj`, `git fetch` and `git push` as standalone commands
        from the repository, without `cd`, pipes, loops, `-C` or `-H`. Only
        then do they run outside the sandbox and match the allow or ask
        rules; otherwise they fail in the sandbox or prompt. Pushes ask once;
        do not retry them with `allowed_domains`. Run one command per call
        instead of a loop.
      - With multiple remotes and no branch upstream, include the Forgejo host
        after the allowed subcommand: `fj pr search -r host/owner/repo`,
        `fj issue search -r host/owner/repo`, `fj pr view 'host/owner/repo#number'`,
        `fj pr status 'host/owner/repo#number'`, `fj issue view 'host/owner/repo#number'`
        or `fj repo view host/owner/repo`. Replace the host, owner, repo and
        number with the target. These forms keep the existing read-only rules;
        writes such as `fj pr create -r host/owner/repo ...` still ask.
      - Set a Forgejo PR or issue body from a file with
        `fj-edit-body pr|issue <number> <file>`.
      - Save a T3 `request_secret` file to 1Password with
        `op-item-from-secret --vault <vault> --title <title> <file>`; it
        deletes the file. Never pass a secret through `$(cat ...)`.
    '';
  };

  home = {
    # Explicitly setting even the default directory also moves .claude.json
    # inside it; Home Manager only exports this for non-default directories.
    sessionVariables.CLAUDE_CONFIG_DIR = config.programs.claude-code.configDir;

    activation.claudeCodeState =
      lib.hm.dag.entryBetween [ "agentToolsCleanup" ] [ "writeBoundary" ] ''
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

      "${config.programs.claude-code.configDir}/themes/catppuccin-mocha.json".source =
        catppuccinMocha;

      "${config.programs.claude-code.configDir}/keybindings.json".source =
        jsonFormat.generate "claude-code-keybindings.json" {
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
