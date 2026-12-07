{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  permissions = import ../../shared/permissions.nix { inherit lib config; };
  dotfiles = (import ../../../../link-dotfiles.nix { inherit lib config repoRoot; }).root;
  forge = import ../../shared/forge.nix { inherit config lib pkgs; };
  # Codex keeps a profile's deny entries even for approved escalations and
  # allow rules, so nothing reaches the host's SSH agent. Like Pi, forge Git
  # goes over HTTPS with the agents' restricted token instead.
  denied = builtins.filter (path: path != forge.agentHome) paths.denied;
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  inherit (permissions)
    commands
    paths
    caches
    state
    sandboxEnv
    ;
  quote = s: ''"${s}"'';
  kittySocketDir = "${config.home.homeDirectory}/.local/state/kitty";
  projects = builtins.dirOf repoRoot;
  # Projects and worktrees, like the other clients, so work in another
  # repository's worktree reaches its Git metadata. Codex still keeps the
  # workspace's own linked Git directory read-only; the zsh wrapper adds it.
  codeRoots = [ projects ] ++ paths.worktreeRoots;
  toCodexRule =
    decision: cmd:
    ''prefix_rule(pattern = [${lib.concatMapStringsSep ", " quote cmd}], decision = "${decision}")'';

  # Codex sandboxes read the whole disk by default; deny everything outside
  # the workspace except Codex's runtime set and the shared tool paths.
  permissionSettings = {
    approval_policy = "on-request";
    approvals_reviewer = "user";
    # Keep local-network and socket restrictions enforced by the proxy.
    features.network_proxy = true;

    default_permissions = "workspace-only";
    permissions = {
      workspace-only = {
        # Built-in workspace writes; our :root deny replaces its whole-disk
        # reads. See docs/agents/permissions.md.
        extends = ":workspace";
        network = {
          enabled = true;
          # Ordinary internet access is allowed. Keep filesystem restrictions
          # and command review; "limited" also blocks non-GET methods.
          mode = "full";
          domains."*" = "allow";
          # Dev servers listen on local ports; this also opens loopback and
          # private-network services.
          allow_local_binding = true;
          allow_upstream_proxy = false;
          # Keep Rex and other user-session control sockets out of the sandbox.
          dangerously_allow_all_unix_sockets = false;
          # Nix builds run through the daemon, outside the agent sandbox.
          unix_sockets = {
            ${paths.nixDaemonSocket} = "allow";
          }
          // lib.genAttrs caches.socketDirs (_: "allow");
        };

        filesystem = {
          ":root" = "deny";
          # Codex's platform runtime bundle, not just ordinary read paths.
          # On macOS this includes /Applications reads and process scratch
          # writes under /tmp and /var/tmp. See docs/agents/permissions.md.
          ":minimal" = "read";
          # `:workspace` grants these, but keep them explicit next to the
          # `:root` deny.
          ":tmpdir" = "write";
          ":slash_tmp" = "write";

          # Override the built-in read-only Git metadata rule.
          ":workspace_roots" = {
            "." = "write";
            ".git" = "write";
          }
          // lib.genAttrs paths.workspaceSecrets (_: "deny");
        }
        # Reads.
        // lib.genAttrs (paths.readonly ++ paths.runtime ++ paths.readable) (_: "read")
        # Host verification, not key access: this profile denies `:root`, so the
        # system known-hosts file needs its own grant.
        // lib.genAttrs paths.knownHosts (_: "read")
        // {
          # Node's OpenSSL startup probes this even for local commands.
          "/System/Library/OpenSSL" = "read";
          "${config.home.homeDirectory}/.codex/skills" = "read";
          # Allow inspecting installed lifecycle hooks without permitting edits
          # to commands that execute outside the agent sandbox.
          "${config.home.homeDirectory}/.codex/hooks.json" = "read";

          # Nix probes the socket before selecting the daemon store. The
          # network allowlist above permits connecting, not filesystem probes.
          ${paths.nixDaemonSocket} = "read";
        }
        # Writes, in the order caches, state, code roots. Later entries win,
        # so code roots override the reads above.
        // lib.genAttrs (caches.writePaths ++ caches.writeFiles ++ state.writePaths) (_: "write")
        // lib.genAttrs codeRoots (_: "write")
        # Read-only and denied paths inside those writes.
        // {
          # Linked live into the home directory; see link-dotfiles.nix.
          ${dotfiles} = "read";
          # The agents' forge token, which the Git credential helper reads.
          ${forge.keystoreDir} = "read";
        }
        // lib.genAttrs denied (_: "deny")
        // lib.genAttrs (lib.concatMap (
          dir: map (pattern: "${dir}/${pattern}") paths.workspaceSecrets
        ) codeRoots) (_: "deny");
      };
      host-sockets = {
        extends = permissionSettings.default_permissions;
        description = "Workspace access with host control sockets";
        filesystem.${paths.rexSocket} = "read";
        network = {
          unix_sockets = {
            ${paths.rexSocket} = "allow";
            # Kitty appends the process ID to its configured socket path.
            ${kittySocketDir} = "allow";
          };
        };
      };
      # T3 Code sends a legacy workspace-write sandbox policy with every turn,
      # which aborts macOS shells under a profile with a `:root` deny (T3 issue
      # #16458). This profile keeps the built-in whole-disk reads and adds only
      # writes and denies on top, so the T3 overlay still has a runtime to run.
      t3-workspace = {
        extends = ":workspace";
        description = "T3 Code turns: built-in workspace plus caches, code roots and credential denies";
        inherit (permissionSettings.permissions.workspace-only) network;
        filesystem = {
          ":workspace_roots" = {
            "." = "write";
            ".git" = "write";
          }
          // lib.genAttrs paths.workspaceSecrets (_: "deny");
        }
        // lib.genAttrs (caches.writePaths ++ caches.writeFiles ++ state.writePaths) (_: "write")
        // lib.genAttrs codeRoots (_: "write")
        // {
          # Linked live into the home directory; see link-dotfiles.nix.
          ${dotfiles} = "read";
        }
        // lib.genAttrs denied (_: "deny")
        // lib.genAttrs (lib.concatMap (
          dir: map (pattern: "${dir}/${pattern}") paths.workspaceSecrets
        ) codeRoots) (_: "deny");
      };
    };
  };

  # Fetches, pulls and remote ref listings skip the prompt when Codex asks to
  # escalate them; they still run in the sandbox over HTTPS.
  remoteReads = [
    [
      "git"
      "fetch"
    ]
    [
      "git"
      "pull"
    ]
    [
      "git"
      "ls-remote"
    ]
  ];

  # Leave routine commands to the sandbox and on-request approval policy.
  # Prompt rules ask even inside the sandbox; allow rules only skip the
  # prompt. The profiles' deny entries keep every command sandboxed, approved
  # escalations included, so host-only commands such as ssh fail in Codex.
  # Codex cannot express exact-only rules.
  commandRules = pkgs.writeText "codex-nix-config.rules" (
    lib.concatMapStringsSep "\n" (toCodexRule "prompt") (
      commands.review ++ map (exe: [ exe ]) commands.hostExecutables
    )
    + "\n"
    + lib.concatMapStringsSep "\n" (toCodexRule "allow") (
      commands.hostReads ++ remoteReads ++ map (exe: [ exe ]) commands.rexWrappers
    )
    + "\n"
    + lib.concatMapStringsSep "\n" (toCodexRule "forbidden") commands.denied
    + "\n"
  );

  # Preserve security features when adding UI feature settings below.
  settings = lib.recursiveUpdate permissionSettings {
    model = "gpt-6.2-sol";
    model_reasoning_effort = "medium";
    plan_mode_reasoning_effort = "high";
    # Compact at 80% of the model's 500k-token context window, like the other
    # CLIs. The limit is in tokens, so revisit it when the model changes.
    model_auto_compact_token_limit = 400000;
    web_search = "live";
    shell_environment_policy.set = sandboxEnv // {
      # Avoid macOS trust-store lookups from sandboxed Node commands. Keep
      # certificate verification and add the same Nix roots used by Go.
      NODE_USE_SYSTEM_CA = "0";
      NODE_EXTRA_CA_CERTS = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
      # Forge SSH remotes switch to HTTPS with the agents' token, as in Pi.
      GIT_CONFIG_GLOBAL = "${forge.gitConfig}";
    };
    features = {
      # Keep @ focused on files; plugins and skills remain available through $.
      mentions_v2 = false;
      apps = false;
      memories = false;
    };
    skills = {
      # Keep $skill-name available without putting the catalog in context.
      include_instructions = false;
      bundled.enabled = false;
      # Record the individual choices shown by /skills. Use paths so a
      # project's skill with the same name is still available.
      config =
        map
          (name: {
            path = "${config.home.homeDirectory}/.codex/skills/.system/${name}/SKILL.md";
            enabled = false;
          })
          [
            "review-agent"
            "skill-creator"
            "skill-installer"
            "openai-docs"
            "imagegen"
          ];
    };
    # Keep these bundled plugins off; private marketplace choices stay mutable.
    plugins =
      lib.genAttrs
        [
          "codex-app-tools@openai-bundled"
          "browser@openai-bundled"
          "unified-computer-use@openai-bundled"
          "computer-use@openai-bundled"
          "visualize@openai-bundled"
          "documents@openai-primary-runtime"
          "pdf@openai-primary-runtime"
          "spreadsheets@openai-primary-runtime"
          "presentations@openai-primary-runtime"
          "template-creator@openai-primary-runtime"
        ]
        (_: {
          enabled = false;
        });

    # Codex only supports built-in status line items (no custom command),
    # so mirror claude-statusline.sh as closely as possible.
    tui = {
      theme = "catppuccin-mocha";
      resume_cwd = "current";
      presets = {
        "0" = {
          label = "Model";
          input = "/model";
        };
        "1" = {
          label = "Review";
          input = "/review";
        };
        "2" = {
          label = "Subagents";
          input = "/subagents";
        };
      };
      status_line_use_colors = true;
      status_line = [
        "model-with-reasoning"
        "current-dir"
        "git-branch"
        "context-used"
        "five-hour-limit"
        "weekly-limit"
        "estimated-thread-cost"
      ];
      keymap.global = {
        open_transcript = [
          "ctrl-o"
          "ctrl-t"
        ];
        # Ctrl+O inspects output across the agent CLIs.
        copy = "alt-y";
      };
      keymap.chat = {
        open_presets = "alt-p";
        increase_reasoning_effort = [
          "alt-t"
          "alt-."
          "shift-up"
        ];
        decrease_reasoning_effort = [
          "alt-shift-t"
          "alt-,"
          "shift-down"
        ];
      };
    };
  };
in
{
  programs.zsh.initContent = builtins.readFile ./codex-command.zsh;

  home.packages = [
    (pkgs.writeShellApplication {
      name = "codex-worktree";
      runtimeInputs = [ pkgs.git ];
      text = builtins.readFile ./codex-worktree.sh;
    })
  ];

  programs.codex = {
    enable = true;
    context = instructions.text;
    # The Homebrew cask provides the CLI; it updates sooner than nixpkgs.
    package = null;
  };

  # Codex writes project trust to the active config, including profile files.
  # Keep both configs and the rules directory outside the Nix store.
  home.activation.codexMutableConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "codex-config";
      path = "${config.home.homeDirectory}/.codex/config.toml";
      format = "toml";
      schema = "codex";
      inherit settings;
    }
    + mergeConfig {
      name = "codex-host-sockets";
      path = "${config.home.homeDirectory}/.codex/host-sockets.config.toml";
      format = "toml";
      schema = "codex";
      settings.default_permissions = "host-sockets";
    }
    + ''
      rules_path="${config.home.homeDirectory}/.codex/rules/nix-config.rules"
      mkdir -p "$(dirname "$rules_path")"
      install -m 0644 ${commandRules} "$rules_path"
    ''
  );
}
