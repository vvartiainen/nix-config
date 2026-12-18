{
  config,
  inputs,
  lib,
  pkgs,
  agentModelsMarkdown,
  ...
}:
let
  cfg = config.agentVm;
  home = config.home.homeDirectory;
  lab = import ./lab.nix;
  clients = import ../shared/agent-hub-clients.nix;
  agentctl = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # The guest holds only this placeholder. The Mac's proxy replaces the
  # Authorization header on the Agent Hub's MCP routes with the real token.
  agentHubToken = "proxy-managed";
  agentHubUrl = "https://${lab.agentHub}/mcp";
  agentHubTokenFile = "${config.xdg.configHome}/agent-hub/token";

  # Written by `just agent-vm-proxy` on the Mac.
  tokenFile = "${config.xdg.configHome}/agent-proxy/token";
  # Read at shell start, so the token never enters the Nix store.
  proxyUrl = "http://${cfg.proxy.client}:$(${lib.getExe' pkgs.coreutils "cat"} ${tokenFile})@${cfg.proxy.host}:${toString cfg.proxy.port}";
  # T3 Code checks the address Tailscale Serve publishes it at, which is the
  # guest's own. The Mac's proxy refuses private addresses, and the tailnet
  # policy lets this node reach no other one.
  noProxy = "127.0.0.1,localhost,::1" + lib.optionalString config.agentVm.tailnet.enable ",.ts.net";

  caBundle = "/etc/ssl/certs/ca-certificates.crt";

  # Tools that ignore the system trust store or need opting in to a proxy.
  trustEnv = {
    NODE_USE_ENV_PROXY = "1";
    NODE_EXTRA_CA_CERTS = caBundle;
    SSL_CERT_FILE = caBundle;
    REQUESTS_CA_BUNDLE = caBundle;
    CURL_CA_BUNDLE = caBundle;
    GIT_SSL_CAINFO = caBundle;
    CARGO_HTTP_CAINFO = caBundle;
    CODEX_CA_CERTIFICATE = caBundle;
    UV_NATIVE_TLS = "1";
  };

  # The proxy replaces these on the wire. Claude Code reads the first, Pi
  # the second; Pi and OpenCode send the OpenCode Go key, and Antigravity
  # CLI the Gemini key. Pi lists a provider's models only when it has a key.
  placeholders = {
    CLAUDE_CODE_OAUTH_TOKEN = "sk-ant-oat01-proxy-managed";
    ANTHROPIC_OAUTH_TOKEN = "sk-ant-oat01-proxy-managed";
    DEEPSEEK_API_KEY = "proxy-managed";
    OPENCODE_API_KEY = "proxy-managed";
    GEMINI_API_KEY = "proxy-managed";
    GH_TOKEN = "github_pat_proxy-managed";
    GITHUB_TOKEN = "github_pat_proxy-managed";
  };

  # `fj` without a stored login sends no credentials, and the proxy adds the
  # forge token. It needs the host only outside a repository with a forge remote.
  forgeEnv.FJ_FALLBACK_HOST = "https://${lab.forge.host}";

  exports =
    vars:
    lib.concatStringsSep "\n  " (
      lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}") vars
    );

  # The shared instructions, with this VM as the environment; a repository's
  # AGENTS.md adds to them.
  instructions = (import ../shared/instructions.nix { inherit agentModelsMarkdown; }).render {
    environment = cfg.instructions;
  };
  defaults = import ../shared/client-defaults.nix;
  claude = import ../shared/claude-settings.nix { inherit lib pkgs; };
  codexShared = import ../shared/codex-settings.nix {
    inherit lib;
    homeDirectory = home;
  };

  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };

  mcpServers =
    extraTransforms:
    lib.mapAttrs (
      _: server: lib.hm.mcp.transformMcpServer { inherit server extraTransforms; }
    ) config.programs.mcp.servers;
  typedMcpServers = mcpServers [ lib.hm.mcp.addType ];
  # Codex names static HTTP headers `http_headers`.
  codexMcpServers = mcpServers [
    (
      server:
      let
        headers = server.headers or { };
      in
      (builtins.removeAttrs server [ "headers" ])
      // lib.optionalAttrs (headers != { }) { http_headers = headers; }
    )
  ];

  # Codex asks to review each new or changed hook and has no setting to turn
  # that off, only this flag. The VM is the boundary, as for approvals.
  codex = pkgs.writeShellApplication {
    name = "codex";
    text = ''
      exec ${lib.getExe pkgs.codex} --dangerously-bypass-hook-trust "$@"
    '';
  };

in
{
  imports = [
    ../clients/opencode/pipeline-status.nix
    ../hooks/agent-hooks.nix
    ../shared/mcp-servers.nix
    ./options.nix
    (import ./skills.nix codexShared.skills.config)
  ];

  # agentctl's hosted mode for hooks and `step run`. The token file holds a
  # placeholder that the Mac's proxy replaces on /mcp/machine.
  xdg.configFile = {
    "agent-hub/config.json".text = builtins.toJSON {
      url = "https://${lab.agentHub}/mcp/machine";
      token_file = agentHubTokenFile;
    };
    "agent-hub/token".text = agentHubToken;
    # The Agent Hub plugin reports sessions and shell commands to the hosted
    # hub. The VM has no sandbox, so it runs agentctl directly.
    "opencode/plugins/nix-config-agent-hub.js".source = clients.opencodePlugin;
  };

  # T3 Code reads `fj`'s stored token and calls the forge API itself, so a
  # proxy-only setup looks signed out to it. The proxy replaces this
  # placeholder like any other. `force` covers a file `fj` wrote earlier.
  xdg.dataFile."forgejo-cli/keys.json" = {
    force = true;
    text = builtins.toJSON {
      hosts.${lab.forge.host} = {
        type = "Application";
        name = "proxy";
        token = "proxy-managed";
      };
    };
  };

  # Antigravity has no plugin; its managed hooks report to the hosted hub.
  agentHooks = {
    antigravity = clients.antigravityHooks (lib.getExe' agentctl "agentctl");
    inherit (clients) commandMarkers;
  };

  home = {
    packages = with pkgs; [
      agentctl
      claude-code
      # The wrapper above: a `let` binding wins over `with pkgs`.
      codex
      pi-coding-agent
      antigravity-cli
      gh
      forgejo-cli
      mcp-nixos
      mise
      jq
      ripgrep
      fd
      lsd
      bat
      delta
      nodejs
      pnpm
      bun
      uv
      python3
      gcc
      gnumake
      just
      tmux
      unzip
      wget
      file
      tree
    ];

    # Agents' global installs; base.nix and the rust module add their own paths.
    sessionPath = [ "${home}/.npm-global/bin" ];
    # Node comes from the read-only store, so `npm -g` needs its own prefix.
    sessionVariables = {
      # The Pi extension and OpenCode plugin run agentctl directly, as their
      # sibling prompt programs do, instead of the host's hook socket.
      AGENT_HUB_AGENTCTL = lib.getExe' agentctl "agentctl";
      NPM_CONFIG_PREFIX = "${home}/.npm-global";
      # Project mise configs load without `mise trust`.
      MISE_TRUSTED_CONFIG_PATHS = home;
      # As on the Mac. The T3 Code server runs in a login shell, so it reads this.
      T3CODE_TELEMETRY_ENABLED = "false";
    };

    file = {
      ".claude/CLAUDE.md".text = instructions;
      ".claude/themes/catppuccin-mocha.json".source = claude.catppuccinMocha;
      ".claude/keybindings.json".source = claude.keybindings;
      ".codex/AGENTS.md".text = instructions;
      ".pi/agent/AGENTS.md".text = instructions;
      ".gemini/AGENTS.md".text = instructions;
      # The Mac's transcript archive job runs this over SSH by this path
      # (agent-transcripts/commands.nix), without the profile on PATH.
      ".local/bin/agent-transcripts-sqlite-snapshot".source = lib.getExe (
        import ../../agent-transcripts/sqlite-snapshot.nix { inherit pkgs; }
      );
    }
    // clients.skillFiles "${inputs.agent-hub}/skills/agent-hub";

    # Sourced by shell-session environments, so every shell gets the proxy.
    sessionVariablesExtra = ''
      if [ -r "${tokenFile}" ]; then
        agent_vm_proxy="${proxyUrl}"
        export HTTP_PROXY="$agent_vm_proxy" HTTPS_PROXY="$agent_vm_proxy"
        export http_proxy="$agent_vm_proxy" https_proxy="$agent_vm_proxy"
        export NO_PROXY="${noProxy}" no_proxy="${noProxy}"
        ${exports (trustEnv // placeholders // forgeEnv)}
        unset agent_vm_proxy
      fi
    '';

    # The CLIs write these files too, so merge the keys in instead of linking.
    activation = {
      claudeCodeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-claude-code-settings";
        schema = "claude";
        path = "${home}/.claude/settings.json";
        settings = claude.settings // {
          permissions.defaultMode = "bypassPermissions";
          skipDangerousModePermissionPrompt = true;
        };
      });
      # The token comes from the proxy, so a new VM skips the login screen.
      claudeCodeState = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-claude-code-state";
        path = "${home}/.claude.json";
        settings = {
          hasCompletedOnboarding = true;
          # Trust in the home directory covers every folder below it, so no
          # workspace asks before it loads project hooks and settings.
          projects.${home}.hasTrustDialogAccepted = true;
          mcpServers = typedMcpServers;
        };
      });
      # T3 Code lists Claude and Codex on its own; Pi and OpenCode need an
      # instance. T3 keeps the directory private, and the merge would create
      # it with the default mode on a new VM.
      t3CodeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        ''
          run mkdir -p ${home}/.t3
          run install -d -m 0700 ${home}/.t3/userdata
        ''
        + mergeConfig {
          name = "agent-vm-t3-code";
          path = "${home}/.t3/userdata/settings.json";
          settings = {
            providerInstances = lib.genAttrs [ "pi" "opencode" ] (driver: {
              inherit driver;
              enabled = true;
            });
            offeredSourceControlProviders = {
              forgejo = true;
              github = true;
            };
          };
        }
      );
      # The Mac's OpenCode Go default, theme and keybindings, with the key in
      # agent-proxy.
      piSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        mergeConfig {
          name = "agent-vm-pi-settings";
          schema = "pi-settings";
          path = "${home}/.pi/agent/settings.json";
          settings = defaults.pi.settings // {
            defaultProjectTrust = "always";
            inherit (defaults.pi) packages;
            # Pi has no hook commands, so the agent-hub plugin's extension
            # reports to Agent Hub; the VM has no sandbox and runs agentctl.
            extensions = [
              (clients.piExtension "${home}/.local/share/agent-skills/plugins")
            ];
          };
        }
        + mergeConfig {
          name = "agent-vm-pi-keybindings";
          schema = "pi-keybindings";
          path = "${home}/.pi/agent/keybindings.json";
          settings = defaults.pi.keybindings;
        }
        + mergeConfig {
          name = "agent-vm-pi-theme";
          schema = "pi-theme";
          path = "${home}/.pi/agent/themes/${baseNameOf (toString defaults.pi.themeFile)}";
          settings = builtins.fromJSON (builtins.readFile defaults.pi.themeFile);
        }
      );
      piWebSearch = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-pi-web-search";
        path = "${home}/.pi/agent/web-search.json";
        settings = defaults.pi.webSearch;
      });
      piMcp = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-pi-mcp";
        path = "${home}/.pi/agent/mcp.json";
        settings.mcpServers = typedMcpServers;
      });
      # A Gemini API key through the proxy instead of a Google sign-in, which
      # would need a keyring and keep a real token in the guest.
      antigravityConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        mergeConfig {
          name = "agent-vm-antigravity-cli-settings";
          path = "${home}/.gemini/antigravity-cli/settings.json";
          settings = {
            modelProvider = "gemini";
            agentMode = "accept-edits";
            toolPermission = "always-proceed";
            allowNonWorkspaceAccess = true;
            enableTerminalSandbox = false;
          };
        }
        + mergeConfig {
          name = "agent-vm-antigravity-mcp";
          path = "${home}/.gemini/config/mcp_config.json";
          settings.mcpServers = import ../clients/antigravity/mcp-servers.nix { inherit lib config; };
        }
      );
      codexConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-codex-config";
        schema = "codex";
        format = "toml";
        path = "${home}/.codex/config.toml";
        settings =
          defaults.codex
          // codexShared
          // {
            approval_policy = "never";
            sandbox_mode = "danger-full-access";
            projects.${home}.trust_level = "trusted";
            mcp_servers = codexMcpServers;
          };
      });
    };
  };

  programs = {
    # Every `.envrc` below the home directory loads without `direnv allow`.
    direnv.config.whitelist.prefix = [ home ];
    # OpenCode rewrites opencode.json, so its settings load after it from
    # home-manager.json through OPENCODE_CONFIG. Its background service stays
    # on: the Mac turns it off so each sandbox runs its own server, and the
    # VM has no sandbox.
    opencode = {
      enable = true;
      context = instructions;
      mutableSettings = true;
      validateFiles.config = true;
      settings = {
        # Pi's default, as on the Mac, through the proxy's OpenCode Go key.
        model = "${defaults.pi.settings.defaultProvider}/${defaults.pi.settings.defaultModel}";
        # OpenCode's agents allow every tool but ask before reading .env
        # files. These rules come after each agent's own, so the subagents
        # keep their limits.
        permissions =
          map
            (resource: {
              action = "read";
              inherit resource;
              effect = "allow";
            })
            [
              "*.env"
              "*.env.*"
            ];
        mcp.servers =
          let
            servers = import ../clients/opencode/mcp-servers.nix { inherit lib config; };
          in
          # The proxy holds the GitHits login, so OpenCode skips its own OAuth.
          servers
          // {
            githits = servers.githits // {
              oauth = false;
            };
          };
      };
    };

    mcp.servers = {
      nixos.url = "https://${lab.mcpNixos}/mcp";
      agent-hub = {
        url = agentHubUrl;
        headers.Authorization = "Bearer ${agentHubToken}";
      };
      # The Mac proxy holds the GitHits OAuth login and replaces this
      # placeholder, so the clients skip their own sign-in.
      githits.headers.Authorization = "Bearer proxy-managed";
    };

    # The guest holds no SSH key, so SSH remotes go over HTTPS, where the
    # proxy adds the forge token.
    git.settings.url = {
      "https://${lab.forge.host}/".insteadOf =
        "ssh://git@${lab.forge.host}:${toString lab.forge.sshPort}/";
      "https://github.com/".insteadOf = [
        "git@github.com:"
        "ssh://git@github.com/"
      ];
    };

    # ~/.profile too, so `sh -lc` (T3's SSH check) sees the variables above.
    bash.enable = true;

    # History stays local: no `atuin login` here.
    atuin.settings.auto_sync = false;
  };
}
