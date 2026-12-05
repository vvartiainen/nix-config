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
  agentSkills = import ../../shared/pi-skills.nix { inherit config; };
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
  permissionSettings = {
    yoloMode = false;
    permissionReviewLog = true;
    promptNotifications = [ "bell" ];
    # Safehouse is the boundary: it confines Pi, its extensions and every
    # command, and denies the secret paths. These rules only ask where a
    # command reaches past it: publishing, host control (Rex, Kitty, Incus)
    # through granted sockets, 1Password and system changes.
    permission = {
      # Built-in and extension tools run inside Safehouse like bash.
      "*" = "allow";
      external_directory = "allow";
      # Other MCP servers can act on services outside Safehouse, so they ask.
      # T3 Code injects its own server over its loopback endpoint; both
      # spellings come from the bridge's public and hidden tool names. The
      # launcher turns off T3's per-call bridge, so keep a review for its
      # irreversible tools. Keys sort after the allows above, and the last
      # matching rule wins.
      mcp =
        let
          t3Servers = [
            "t3-code"
            "t3_code"
          ];
        in
        {
          "*" = "ask";
        }
        // lib.genAttrs t3Servers (_: "allow")
        // lib.genAttrs (lib.concatMap (server: [
          "${server}:pull_request_merge"
          "${server}:t3_project_delete"
        ]) t3Servers) (_: "ask");
      # Asking per command only prompted for ordinary work and ended in
      # session-wide `*` grants. The sandbox still bounds Nix store writes:
      # builds reach the granted daemon socket and run outside the sandbox.
      # The extension still floors `sh -c`/`eval`, indirection wrappers
      # (`sudo`, `xargs`, `find -exec`) and unparseable input to ask.
      bash =
        {
          "*" = "allow";
        }
        // rules "ask" (
          policy.commands.review
          ++ map (exe: [ exe ]) (lib.concatMap spellings policy.commands.hostExecutables)
        )
        # GET-only `gh api` reads, sorting after the `gh api *` ask; a later
        # method flag sorts after the allow and asks again.
        // rules "allow" policy.commands.apiReads
        // lib.genAttrs (lib.concatMap (
          cmd: map (flag: "${commandString cmd} * ${flag}") policy.commands.apiMethodFlags
        ) policy.commands.apiReads) (_: "ask")
        // rules "allow" (map (exe: [ exe ]) (lib.concatMap spellings policy.commands.rexWrappers))
        // rules "allow" policy.commands.hostInspection
        // lib.genAttrs (map commandString policy.commands.hostExact) (_: "allow")
        // rules "deny" policy.commands.denied
        // lib.genAttrs policy.commands.deniedPatterns (_: "deny");
      # Safehouse denies secret files; Pi's own credentials sit in its
      # writable state, so keep model tools away from them here.
      path = {
        "*" = "allow";
        "${agentDir}/auth.json" = "deny";
      };
    };
  };
  sandboxSpec = pkgs.writeText "pi-safehouse.json" (
    builtins.toJSON {
      inherit agentDir;
      # Nix replies with the daemon's store, so a readable socket path is what
      # makes evaluation and builds work; the agent never writes the store.
      nixDaemonSocket = policy.paths.nixDaemonSocket;
      # The local Rex server, so `rex-read` and `rex-view` run without a
      # prompt and the read-only Rex commands the rules allow reach it. Every
      # other Rex command still asks first.
      hostSockets = [ policy.paths.rexSocket ];
      # OpenTofu and Terraform plugin sockets stay in an agent-owned cache
      # directory, like the Claude and Codex grants.
      socketDirs = policy.caches.socketDirs;
      # System SSH host keys from the private darwin module. Safehouse resolves
      # the paths it grants, and these are symlinks into the store, so the
      # launcher grants each spelling by literal instead.
      inherit (policy.paths) knownHosts;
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
          # Read-only ville-skills checkout behind the skills in Pi's settings.
          agentSkills.root
        ];
      # Sandbox-only commands, ahead of the profile on PATH.
      pathPrepend = [ "${forge.fj}/bin" ];
      # Like Claude and Codex, write the projects and worktrees, so work in
      # another repository's worktree reaches its Git metadata. Credential,
      # key and `.env` denies still apply inside, and the launcher protects
      # the Git config of each repository it finds there.
      codeRoots = projectRoots ++ policy.paths.worktreeRoots;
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
