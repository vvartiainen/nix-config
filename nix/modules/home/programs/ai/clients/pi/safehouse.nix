# The Safehouse launcher Pi and OpenCode share: pi-safehouse.py with a spec
# built from the shared policy. Clients add their own state, secrets and
# environment; see docs/agents/permissions.md.
{
  lib,
  pkgs,
  config,
  repoRoot,
}:
let
  policy = import ../../shared/permissions/default.nix { inherit lib config repoRoot; };
  forge = import ../../shared/forge/default.nix { inherit config lib pkgs; };
in
{
  inherit policy forge;

  mkLauncher =
    name: spec: program:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        pkgs.git
        pkgs.python3
      ];
      text = ''
        exec python3 -I ${./pi-safehouse.py} ${spec} ${lib.getExe pkgs.agent-safehouse} \
          ${program} "$@"
      '';
    };

  # ownSecrets: the client's own login and state, which it reads at startup
  # and refreshes while running. Its permission rules keep model tools away
  # from them; a shell command can still read them (docs/agents/permissions.md).
  mkSpec =
    fileName:
    {
      ownSecrets ? [ ],
      hostSockets ? [ ],
      writable ? [ ],
      readable ? [ ],
      protected ? [ ],
      env ? { },
      extra ? { },
    }:
    pkgs.writeText fileName (
      builtins.toJSON (
        {
          hostSockets = config.agentMcp.gatewaySockets ++ hostSockets;
          # Nix replies with the daemon's store, so a readable socket path is what
          # makes evaluation and builds work; the agent never writes the store.
          nixDaemonSocket = policy.paths.nixDaemonSocket;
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
            ++ map (path: "${config.home.homeDirectory}/${path}") [
              ".cargo"
              "golang"
            ]
            ++ [
              # The agent-only forge home. The sandbox's `fj` wrapper and git read
              # the restricted token here instead of relying on the keychain or
              # SSH authentication.
              forge.keystoreDir
              forge.githubDir
            ]
            ++ readable;
          pathPrepend = [
            "${forge.fj}/bin"
            "${forge.gh}/bin"
          ];
          # Like the other clients, write the projects and worktrees, so work in
          # another repository's worktree reaches its Git metadata. Credential
          # and personal key denies still apply inside, and the launcher protects
          # the Git config of each repository it finds there.
          inherit (policy) codeRoots;
          writable = policy.caches.writePaths ++ policy.state.writePaths ++ writable ++ policy.codeRoots;
          writableFiles = policy.caches.writeFiles;
          # The sandbox uses the agent forge token, through the keystore grant
          # above.
          denied = lib.subtractLists ([ forge.agentHome ] ++ ownSecrets) policy.paths.denied;
          inherit (policy.paths) projectHooks;
          # Personal key and certificate files, as globs. Fixtures elsewhere,
          # including the Nix store's, stay readable for evaluation and tests.
          inherit (policy.paths) personalKeyPatterns;
          protected = [ policy.dotfiles ] ++ protected;
          # Nixpkgs' OpenSSL, which Node uses, has no roots when SSL_CERT_FILE is
          # unreadable. Safehouse can't follow /etc/ssl/certs through /etc/static.
          env =
            forge.env policy.sandboxEnv
            // {
              SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
              # Chrome's inner sandbox cannot start inside Safehouse's outer
              # Seatbelt sandbox, which still confines the browser; Claude and
              # Codex run Playwright outside their sandbox and keep it enabled.
              PLAYWRIGHT_MCP_SANDBOX = "false";
            }
            // env;
        }
        // extra
      )
    );
}
