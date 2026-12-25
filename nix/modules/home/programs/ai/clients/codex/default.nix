{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
  permissions = import ../../permissions { inherit lib config repoRoot; };
  forge = import ../../forge { inherit config lib pkgs; };
  # Deny entries survive approved escalations, so the agent forge home stays readable.
  denied = builtins.filter (path: path != forge.agentHome) paths.denied;
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  defaults = (import ../defaults.nix).codex;
  baseSettings = import ./settings.nix {
    inherit lib;
    homeDirectory = config.home.homeDirectory;
  };
  inherit (permissions)
    commands
    dotfiles
    codeRoots
    paths
    caches
    sandboxEnv
    ;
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
  toCodexRule =
    decision: cmd:
    ''prefix_rule(pattern = [${lib.concatMapStringsSep ", " quote cmd}], decision = "${decision}")'';

  workspaceFilesystem = {
    ":workspace_roots" = {
      "." = "write";
      ".git" = "write";
    };
    # Live-linked into the home directory.
    ${dotfiles} = "read";
  }
  // lib.genAttrs (caches.writePaths ++ caches.writeFiles ++ codeRoots) (_: "write")
  // lib.genAttrs (denied ++ paths.personalKeyPatterns ++ paths.personalEnvPatterns) (_: "deny");

  permissionSettings = {
    approval_policy = "on-request";
    approvals_reviewer = "user";
    features.network_proxy = true;

    default_permissions = "workspace-only";
    permissions = {
      workspace-only = {
        extends = ":workspace";
        network = {
          enabled = true;
          mode = "full";
          domains."*" = "allow";
          allow_local_binding = true;
          allow_upstream_proxy = false;
          dangerously_allow_all_unix_sockets = false;
          unix_sockets = {
            ${paths.nixDaemonSocket} = "allow";
          }
          // lib.genAttrs (
            caches.socketDirs ++ lib.optional config.agentBrowser.enable config.agentBrowser.socketsDir
          ) (_: "allow");
        };

        filesystem = {
          ":root" = "deny";
          ":minimal" = "read";
          ":tmpdir" = "write";
          ":slash_tmp" = "write";
        }
        // lib.genAttrs (paths.readonly ++ paths.runtime ++ paths.readable) (_: "read")
        // lib.genAttrs paths.knownHosts (_: "read")
        // {
          # Node's OpenSSL startup probes this.
          "/System/Library/OpenSSL" = "read";
          "${config.home.homeDirectory}/.codex/skills" = "read";
          # Read only: hooks run outside the agent sandbox.
          "${config.home.homeDirectory}/.codex/hooks.json" = "read";

          # Nix probes the socket before selecting the daemon store.
          ${paths.nixDaemonSocket} = "read";
          ${forge.keystoreDir} = "read";
          ${forge.githubDir} = "read";
        }
        // workspaceFilesystem;
      };
      # A :root deny blocks the macOS helper on T3's legacy turns, so keep :workspace reads.
      t3-workspace = {
        extends = ":workspace";
        description = "T3 Code turns: built-in workspace plus caches, code roots and credential denies";
        inherit (permissionSettings.permissions.workspace-only) network;
        filesystem = workspaceFilesystem // lib.genAttrs privateData (_: "deny");
      };
    };
  };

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

  # Allow rules only skip the prompt: the profiles' denies keep commands sandboxed.
  # Codex cannot express exact-only rules.
  commandRules = pkgs.writeText "codex-nix-config.rules" (
    lib.concatMapStringsSep "\n" (toCodexRule "prompt") (
      commands.review ++ map (exe: [ exe ]) commands.hostExecutables
    )
    + "\n"
    + lib.concatMapStringsSep "\n" (toCodexRule "allow") (commands.hostReads ++ remoteReads)
    + "\n"
    + lib.concatMapStringsSep "\n" (toCodexRule "forbidden") (commands.denied ++ commands.deniedExact)
    + "\n"
  );

  settings = lib.recursiveUpdate permissionSettings (
    baseSettings
    // {
      cli_auth_credentials_store = "keyring";
      mcp_oauth_credentials_store = "keyring";
      mcp_servers =
        lib.mapAttrs (
          _: server: lib.hm.mcp.transformMcpServer { inherit server; }
        ) config.programs.mcp.servers
        // config.agentMcp.codexOnlyServers;
      shell_environment_policy.set =
        forge.env sandboxEnv
        // config.agentBrowser.clientEnv
        // {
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

  home.activation.codexMutableConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "codex-config";
      path = "${config.home.homeDirectory}/.codex/config.toml";
      format = "toml";
      schema = "codex";
      settings = defaults // settings;
    }
    + ''
      rules_path="${config.home.homeDirectory}/.codex/rules/nix-config.rules"
      mkdir -p "$(dirname "$rules_path")"
      install -m 0644 ${commandRules} "$rules_path"
    ''
  );
}
