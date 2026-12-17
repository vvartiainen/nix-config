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
  permissions = import ../../shared/permissions/default.nix { inherit lib config repoRoot; };
  forge = import ../../shared/forge/default.nix { inherit config lib pkgs; };
  # Codex keeps a profile's deny entries even for approved escalations and
  # allow rules, so nothing reaches the host's SSH agent. Like Pi, forge Git
  # goes over HTTPS with the agents' restricted token instead.
  denied = builtins.filter (path: path != forge.agentHome) paths.denied;
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  defaults = (import ../../shared/client-defaults.nix).codex;
  sharedSettings = import ../../shared/codex-settings.nix {
    inherit lib;
    homeDirectory = config.home.homeDirectory;
  };
  inherit (permissions)
    commands
    dotfiles
    codeRoots
    paths
    caches
    state
    sandboxEnv
    ;
  secretPatterns = paths.personalKeyPatterns;
  # Codex adds an unlink deny for every ancestor of a scoped deny glob, which
  # blocks directory renames under every project and worktree. A root-anchored
  # literal basename gets no ancestor rule and still denies the file wherever
  # it moves. See workspaceSecretNames.
  envDenies = map (name: "/**/${name}") paths.workspaceSecretNames;
  # Personal data that the other profiles never grant. The T3 profile reads
  # the whole disk, so it names these to stay close to them.
  privateData = map (path: "${config.home.homeDirectory}/${path}") [
    "Desktop"
    "Documents"
    "Library/Containers"
    "Library/Group Containers"
    "Library/Mail"
    "Library/Messages"
    "Library/Safari"
  ];
  quote = s: ''"${s}"'';
  kittySocketDir = "${config.home.homeDirectory}/.local/state/kitty";
  toCodexRule =
    decision: cmd:
    ''prefix_rule(pattern = [${lib.concatMapStringsSep ", " quote cmd}], decision = "${decision}")'';

  # Both profiles share workspace, cache and credential rules. Terminal Codex
  # additionally restricts reads to the runtime and selected home directories.
  workspaceFilesystem = {
    # The zsh launcher adds linked worktrees' shared Git directories.
    ":workspace_roots" = {
      "." = "write";
      ".git" = "write";
    }
    // lib.genAttrs paths.projectHooks (_: "read");
    # The main checkout's dotfiles are live-linked into the home directory.
    ${dotfiles} = "read";
  }
  // lib.genAttrs (caches.writePaths ++ caches.writeFiles ++ state.writePaths ++ codeRoots) (
    _: "write"
  )
  // lib.genAttrs (denied ++ secretPatterns ++ envDenies) (_: "deny");

  permissionSettings = {
    approval_policy = "on-request";
    approvals_reviewer = "user";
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
          dangerously_allow_all_unix_sockets = false;
          # Nix builds run through the daemon, outside the agent sandbox.
          unix_sockets = {
            ${paths.nixDaemonSocket} = "allow";
          }
          // lib.genAttrs (
            caches.socketDirs
            # playwright-cli's daemon sockets; the browser itself runs in the
            # agent browser service.
            ++ lib.optional config.agentBrowser.enable config.agentBrowser.socketsDir
          ) (_: "allow");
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
          ${forge.keystoreDir} = "read";
        }
        // workspaceFilesystem;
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
      # A :root deny also blocks the macOS helper on T3's legacy Supervised
      # and extra-root turns. Keep :workspace reads with explicit private denies.
      t3-workspace = {
        extends = ":workspace";
        description = "T3 Code turns: built-in workspace plus caches, code roots and credential denies";
        inherit (permissionSettings.permissions.workspace-only) network;
        filesystem = workspaceFilesystem // lib.genAttrs privateData (_: "deny");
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
    + lib.concatMapStringsSep "\n" (toCodexRule "allow") (commands.hostReads ++ remoteReads)
    + "\n"
    + lib.concatMapStringsSep "\n" (toCodexRule "forbidden") commands.denied
    + "\n"
  );

  settings = lib.recursiveUpdate permissionSettings (
    sharedSettings
    // {
      # The Mac keeps Codex credentials in the login Keychain. The agent VM sets
      # its own Codex config and keeps file storage for its credential proxy.
      cli_auth_credentials_store = "keyring";
      mcp_oauth_credentials_store = "keyring";
      mcp_servers =
        lib.mapAttrs (
          _: server: lib.hm.mcp.transformMcpServer { inherit server; }
        ) config.programs.mcp.servers
        // config.agentMcp.codexOnlyServers;
      shell_environment_policy.set =
        sandboxEnv
        // forge.sandboxEnv
        # The sandbox cannot launch Chromium; Playwright Test and playwright-cli
        # use the sandboxed browser service.
        // config.agentBrowser.clientEnv
        // {
          # Avoid macOS trust-store lookups from sandboxed Node commands. Keep
          # certificate verification and add the same Nix roots used by Go.
          NODE_USE_SYSTEM_CA = "0";
          NODE_EXTRA_CA_CERTS = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        };
    }
  );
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
      settings = defaults // settings;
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
