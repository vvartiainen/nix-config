{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  policy = import ../../shared/permissions.nix { inherit lib config; };
  forge = import ../../shared/forge.nix { inherit config lib pkgs; };
  agentDir = config.programs.pi-coding-agent.configDir;
  sshDir = "${config.home.homeDirectory}/.ssh";
  # The projects next to this checkout. A checkout placed directly under
  # $HOME or / would turn the write grant into the whole directory.
  projects = builtins.dirOf repoRoot;
  projectRoots = lib.optional (
    lib.hasPrefix "/" projects && projects != "/" && projects != config.home.homeDirectory
  ) projects;
  # Safehouse's ssh integration denies the whole `~/.ssh` subtree and then
  # allows the connection files, so the shared directory deny would undo it.
  # Drop it here and deny key material on the permission layer instead. Pi
  # alone uses the agent forge token, through the keystore grant below.
  denied = builtins.filter (
    path: path != sshDir && path != forge.agentHome
  ) policy.paths.denied;
  permissionFile = "${agentDir}/extensions/pi-permission-system/config.json";
  commandString = cmd: builtins.unsafeDiscardStringContext (lib.concatStringsSep " " cmd);
  rules = value: commands: lib.genAttrs (map (cmd: "${commandString cmd} *") commands) (_: value);
  # Pi matches the command name as typed, so a path with spaces also needs
  # its quoted and escaped spellings, e.g. Rex's app-bundled CLI. Rules are
  # last-match-wins and toJSON sorts keys, so a key must not sort before the
  # "*" catch-all: `?` stands for either quote.
  spellings =
    exe:
    [ exe ]
    ++ lib.optionals (lib.hasInfix " " exe) [
      "?${exe}?"
      (lib.replaceStrings [ " " ] [ "\\ " ] exe)
    ];
  # Mirror the OS deny list on the permission layer. The sandbox is the
  # boundary, but an exact-path deny misses a directory read, so deny each
  # secret path and everything beneath it too.
  secretPathRules = lib.genAttrs (
    lib.concatMap (path: [
      path
      "${path}/*"
    ]) denied
  ) (_: "deny");
  permissionSettings = {
    yoloMode = false;
    permissionReviewLog = true;
    promptNotifications = [ "bell" ];
    permission = {
      "*" = "ask";
      read = "allow";
      write = "allow";
      edit = "allow";
      grep = "allow";
      find = "allow";
      ls = "allow";
      skill = "allow";
      # Pi's deferred-tool discovery reads tool metadata, not files.
      tool_search = "allow";
      # The pinned web extension runs inside Safehouse too. Allow its exact
      # research surfaces without approving arbitrary new extension tools.
      web_enable = "allow";
      web_search = "allow";
      source_check = "allow";
      fetch_content = "allow";
      get_search_content = "allow";
      # The kernel enforces external filesystem boundaries. Unknown tools,
      # including direct MCP tools, still require approval.
      external_directory = "allow";
      # T3 Code injects its own server over its loopback endpoint and gates every
      # call with its runtime mode, so asking on the permission layer would
      # prompt twice for the same tool. Both spellings come from the bridge's
      # public and hidden tool names; T3 itself is the endpoint's owner.
      mcp =
        {
          "*" = "ask";
        }
        // lib.genAttrs [
          "t3-code"
          "t3_code"
        ] (_: "allow")
        # The launcher turns off T3's per-call bridge, so keep a review for
        # its irreversible tools. Keys sort after the allows above, and the
        # last matching rule wins.
        // lib.genAttrs [
          "t3_code:pull_request_merge"
          "t3_code:t3_project_delete"
        ] (_: "ask");
      # Safehouse bounds what a command can touch and the path rules above still
      # deny secrets, so asking per command only prompted for ordinary work and
      # ended in session-wide `*` grants. Allow bash instead and keep asking
      # for host control such as Rex. The sandbox still bounds Nix store writes:
      # builds reach the granted daemon socket and run outside the sandbox. The
      # extension still floors `sh -c`/`eval`, indirection wrappers (`sudo`,
      # `xargs`, `find -exec`) and unparseable input to ask. Git fetch, pull and
      # push stay inside Safehouse.
      bash =
        {
          "*" = "allow";
        }
        // rules "ask" (
          policy.commands.review
          ++ map (exe: [ exe ]) (lib.concatMap spellings policy.commands.hostExecutables)
        )
        // rules "allow" policy.commands.hostInspection
        // lib.genAttrs (map commandString policy.commands.hostExact) (_: "allow")
        // rules "deny" policy.commands.denied
        // lib.genAttrs policy.commands.deniedPatterns (_: "deny");
      path =
        {
          "*" = "allow";
          # Dotenv files by name, not every name containing `.env.` such as
          # `client.env.ts`.
          ".env" = "deny";
          ".env.*" = "deny";
          "*/.env" = "deny";
          "*/.env.*" = "deny";
          ".env.example" = "allow";
          "*/.env.example" = "allow";
          "*.pem" = "deny";
          "*.key" = "deny";
          # Pi itself needs its credentials; model tools do not.
          "${agentDir}/auth.json" = "deny";
          # The sandbox denies private keys outright; keep the model from asking
          # for them, while `ssh` still reads config and known_hosts.
          "${sshDir}/id_*" = "deny";
          "${sshDir}/*.pem" = "deny";
          "${sshDir}/*.key" = "deny";
        }
        // secretPathRules;
    };
  };
  sandboxSpec = pkgs.writeText "pi-safehouse.json" (
    builtins.toJSON {
      inherit agentDir;
      # Nix replies with the daemon's store, so a readable socket path is what
      # makes evaluation and builds work; the agent never writes the store.
      nixDaemonSocket = policy.paths.nixDaemonSocket;
      # OpenTofu and Terraform plugin sockets stay in an agent-owned cache
      # directory, like the Claude and Codex grants.
      socketDirs = policy.caches.socketDirs;
      readable =
        policy.paths.readonly
        ++ policy.paths.runtime
        ++ policy.paths.hostShared
        # The agent-only forge home: its `fj` wrapper shadows the profile one,
        # and this grant lets `fj` and git read the restricted token there
        # instead of relying on the keychain or SSH authentication.
        ++ [
          "${config.home.homeDirectory}/.agents"
          forge.keystoreDir
        ];
      # Sandbox-only commands, ahead of the profile on PATH.
      pathPrepend = [ "${forge.fj}/bin" ];
      # Like Claude and Codex, write the projects and worktrees, so work in
      # another repository's worktree reaches its Git metadata. Credential,
      # key and `.env` denies still apply inside, and the launcher protects
      # each project's Git config.
      projects = projectRoots;
      writable = policy.caches.writePaths ++ [ agentDir ] ++ projectRoots ++ policy.paths.worktreeRoots;
      inherit denied;
      protected = [
        permissionFile
        "${agentDir}/settings.json"
        "${agentDir}/models.json"
        "${agentDir}/keybindings.json"
        "${agentDir}/agents"
        # Persisting an MCP server would run its command in later sessions.
        "${agentDir}/mcp.json"
      ];
      # Nixpkgs' OpenSSL, which Node uses, has no roots when SSL_CERT_FILE is
      # unreadable. Safehouse can't follow /etc/ssl/certs through /etc/static.
      env =
        policy.sandboxEnv
        // {
          SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
          # Forge SSH remotes switch to HTTPS with the restricted token, and the
          # keychain credential helper is dropped.
          GIT_CONFIG_GLOBAL = "${forge.gitConfig}";
          # `fj` has no configurable default host, so repository arguments can
          # leave it out.
          FJ_FALLBACK_HOST = "https://${forge.host}";
        }
        # A GUI host may supply launchd's agent even when workstation SSH
        # selects 1Password. Use the declared agent for both policy and tools.
        // lib.optionalAttrs (config.home.sessionVariables ? SSH_AUTH_SOCK) {
          SSH_AUTH_SOCK =
            lib.replaceStrings [ "$HOME" "\${HOME}" ] [ config.home.homeDirectory config.home.homeDirectory ]
              config.home.sessionVariables.SSH_AUTH_SOCK;
        };
    }
  );
in
{
  programs.pi-coding-agent.package = pkgs.writeShellApplication {
    name = "pi";
    runtimeInputs = [ pkgs.git ];
    text = ''
      exec ${lib.getExe pkgs.python3} -I ${./pi-safehouse.py} \
        ${sandboxSpec} ${lib.getExe pkgs.agent-safehouse} ${lib.getExe pkgs.pi-coding-agent} "$@"
    '';
  };

  home.file."${permissionFile}".text = builtins.toJSON permissionSettings;

  # App-hosted sessions (T3 Code drives Pi over RPC and injects its own
  # extension) can start the unwrapped binary from this stable path instead of
  # a store path that moves with every update. The tradeoff is explicit: no
  # Safehouse boundary, only the host app's own approvals.
  home.file.".local/bin/pi-unsandboxed".source = lib.getExe pkgs.pi-coding-agent;
}
