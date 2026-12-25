{
  lib,
  pkgs,
  config,
  repoRoot,
}:
let
  policy = import ../permissions { inherit lib config repoRoot; };
  forge = import ../forge { inherit config lib pkgs; };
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
        exec python3 -I ${./safehouse.py} ${spec} ${lib.getExe pkgs.agent-safehouse} \
          ${program} "$@"
      '';
    };

  # ownSecrets: the client's login, which its rules must keep from model tools;
  # a shell command can still read them.
  mkSpec =
    fileName:
    {
      ownSecrets ? [ ],
      hookSocket ? null,
      writable ? [ ],
      readable ? [ ],
      protected ? [ ],
      env ? { },
      extra ? { },
    }:
    pkgs.writeText fileName (
      builtins.toJSON (
        {
          hostSockets = config.agentMcp.gatewaySockets ++ lib.optional (hookSocket != null) hookSocket;
          nixDaemonSocket = policy.paths.nixDaemonSocket;
          socketDirs = policy.caches.socketDirs;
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
              forge.keystoreDir
              forge.githubDir
            ]
            ++ readable;
          pathPrepend = [
            "${forge.fj}/bin"
            "${forge.gh}/bin"
          ];
          inherit (policy) codeRoots;
          writable = policy.caches.writePaths ++ writable ++ policy.codeRoots;
          writableFiles = policy.caches.writeFiles;
          denied = lib.subtractLists ([ forge.agentHome ] ++ ownSecrets) policy.paths.denied;
          inherit (policy.paths) personalKeyPatterns;
          protected = [ policy.dotfiles ] ++ protected;
          env =
            forge.env policy.sandboxEnv
            // {
              # Chrome's inner sandbox cannot start inside Safehouse, which still confines it.
              PLAYWRIGHT_MCP_SANDBOX = "false";
            }
            // lib.optionalAttrs (hookSocket != null) { AGENT_HUB_HOOK_SOCKET = hookSocket; }
            // env;
        }
        // extra
      )
    );
}
