{
  config,
  lib,
  pkgs,
  repoRoot,
  ...
}:
let
  cfg = config.agentBrowser;
  home = config.home.homeDirectory;
  # The broker keeps its installs and npm cache under the agents' state area.
  stateDir = "${config.xdg.stateHome}/agents/browser";
  logFile = "${home}/Library/Logs/agent-browser.log";

  safehouse = import ../clients/pi/safehouse.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  policy = import ../permissions/default.nix { inherit lib config repoRoot; };

  # Unlike client specs, the browser service grants no projects or host
  # reads: only its own installs and Playwright's browser cache. The shared
  # policy still denies credentials inside those writable roots.
  spec = pkgs.writeText "agent-browser-safehouse.json" (
    builtins.toJSON {
      name = "agent-browser";
      readable = [ ];
      writable = [
        stateDir
        "${home}/Library/Caches/ms-playwright"
      ];
      denied = policy.paths.denied;
      protected = [ ];
      env = {
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        npm_config_cache = "${stateDir}/npm";
      };
    }
  );
  # playwright-cli attaches to the service instead of launching a browser. The
  # broker passes the query on, and the server needs the browser named there.
  cliConfig = pkgs.writeText "agent-browser-cli.json" (
    builtins.toJSON { browser.remoteEndpoint = "${cfg.endpoint}?browser=chromium"; }
  );
  sandboxedNode = safehouse.mkLauncher "agent-browser-node" spec (lib.getExe pkgs.nodejs);
in
{
  options.agentBrowser = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = pkgs.stdenv.hostPlatform.isDarwin;
      description = ''
        Run the agent browser broker as a launchd user agent and point
        Claude Code and Codex at it. Their macOS sandboxes cannot launch
        Chromium; Playwright Test connects to the sandboxed browser service.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 39217;
      description = "Loopback port the agent browser broker listens on.";
    };

    endpoint = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "ws://127.0.0.1:${toString cfg.port}/";
      description = "Playwright Test WebSocket endpoint for the agent browser broker.";
    };

    socketsDir = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${config.xdg.cacheHome}/agents/playwright";
      description = ''
        Directory for playwright-cli's daemon sockets in clients whose sandbox
        refuses UNIX sockets in the temp directory. They allow this one.
      '';
    };

    clientEnv = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      readOnly = true;
      default = lib.optionalAttrs cfg.enable {
        PW_TEST_CONNECT_WS_ENDPOINT = cfg.endpoint;
        PLAYWRIGHT_MCP_CONFIG = "${cliConfig}";
        PWTEST_SOCKETS_DIR = cfg.socketsDir;
      };
      description = ''
        Environment for clients whose sandbox cannot launch Chromium: Playwright
        Test and playwright-cli connect to the browser service instead.
      '';
    };
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isDarwin) {
    # launchd refuses a missing WorkingDirectory, and Codex only matches a
    # socket directory that exists, so create both at activation. The launcher and broker start nothing at evaluation time.
    home.activation.agentBrowserState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p -m 0700 ${lib.escapeShellArg stateDir} ${lib.escapeShellArg cfg.socketsDir}
    '';

    launchd.agents.agent-browser = {
      enable = true;
      config = {
        ProgramArguments = [
          (lib.getExe' pkgs.python3 "python3")
          "-I"
          "${./agent-browser.py}"
          "--port"
          (toString cfg.port)
          "--state-dir"
          stateDir
          "--sandboxed-node"
          (lib.getExe sandboxedNode)
          "--npm-cli"
          "${pkgs.nodejs}/lib/node_modules/npm/bin/npm-cli.js"
        ];
        WorkingDirectory = stateDir;
        RunAtLoad = true;
        KeepAlive = true;
        ProcessType = "Background";
        StandardOutPath = logFile;
        StandardErrorPath = logFile;
      };
    };
  };
}
