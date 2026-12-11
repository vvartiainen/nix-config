{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.home.homeDirectory;

  # Written by `just agent-vm-proxy` on the Mac.
  tokenFile = "${config.xdg.configHome}/agent-proxy/token";
  # Read at shell start, so the token never enters the Nix store.
  proxyUrl = "http://agent-vm:$(${lib.getExe' pkgs.coreutils "cat"} ${tokenFile})@127.0.0.1:3128";
  noProxy = "127.0.0.1,localhost,::1";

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
  # the second.
  placeholders = {
    CLAUDE_CODE_OAUTH_TOKEN = "sk-ant-oat01-proxy-managed";
    ANTHROPIC_OAUTH_TOKEN = "sk-ant-oat01-proxy-managed";
    DEEPSEEK_API_KEY = "proxy-managed";
    GH_TOKEN = "github_pat_proxy-managed";
    GITHUB_TOKEN = "github_pat_proxy-managed";
  };

  exports =
    vars:
    lib.concatStringsSep "\n  " (
      lib.mapAttrsToList (name: value: "export ${name}=${lib.escapeShellArg value}") vars
    );

  # Global instructions for every CLI; a repository's AGENTS.md adds to them.
  instructions = ''
    # agent-vm

    You are `agent` in a disposable Linux VM on the user's Mac. You run without
    permission prompts and `sudo` needs no password.

    - The VM can be rebuilt at any time. Push work you want to keep.
    - Docker and Compose are available for services, databases, builds and
      end-to-end tests.
    - Install tools with `nix shell nixpkgs#<package>`, `nix profile add
      nixpkgs#<package>`, a project's `nix develop`, or `mise`. `npm -g`, `uv
      tool`, `go install` and `cargo install` install into the home directory.
      The home configuration comes from the nix-config repository on the Mac
      (`homeConfigurations.agent-vm`), so do not edit files it manages.
    - The public internet is reachable. The Mac, its local network and the
      tailnet are not.
    - When `HTTPS_PROXY` is set, a credential proxy on the Mac adds the real
      tokens on the wire and logs each request. The tokens in the environment
      are placeholders, so do not log in to the CLIs. Clone and push over HTTPS.
    - Never add trailers such as Co-Authored-By to commits or pull requests.
  '';

  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };

  mcpServers =
    extraTransforms:
    lib.mapAttrs (
      _: server: lib.hm.mcp.transformMcpServer { inherit server extraTransforms; }
    ) config.programs.mcp.servers;
  typedMcpServers = mcpServers [ lib.hm.mcp.addType ];

  lab = import ./lab.nix;
in
{
  imports = [
    ../shared/mcp-servers.nix
    ./skills.nix
  ];

  home = {
    packages = with pkgs; [
      claude-code
      codex
      pi-coding-agent
      gh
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
    sessionVariables.NPM_CONFIG_PREFIX = "${home}/.npm-global";

    file = {
      ".claude/CLAUDE.md".text = instructions;
      ".codex/AGENTS.md".text = instructions;
      ".pi/agent/AGENTS.md".text = instructions;
    };

    # Sourced by shell-session environments, so every shell gets the proxy.
    sessionVariablesExtra = ''
      if [ -r "${tokenFile}" ]; then
        agent_vm_proxy="${proxyUrl}"
        export HTTP_PROXY="$agent_vm_proxy" HTTPS_PROXY="$agent_vm_proxy"
        export http_proxy="$agent_vm_proxy" https_proxy="$agent_vm_proxy"
        export NO_PROXY="${noProxy}" no_proxy="${noProxy}"
        ${exports (trustEnv // placeholders)}
        unset agent_vm_proxy
      fi
    '';

    # The CLIs write these files too, so merge the keys in instead of linking.
    activation = {
      claudeCodeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-claude-code-settings";
        schema = "claude";
        path = "${home}/.claude/settings.json";
        settings = {
          permissions.defaultMode = "bypassPermissions";
          skipDangerousModePermissionPrompt = true;
          attribution = {
            commit = "";
            pr = "";
          };
        };
      });
      # The token comes from the proxy, so a new VM skips the login screen.
      claudeCodeState = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-claude-code-state";
        path = "${home}/.claude.json";
        settings = {
          hasCompletedOnboarding = true;
          mcpServers = typedMcpServers;
        };
      });
      # DeepSeek by default, as on the Mac; its key is in agent-proxy.
      piSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-pi-settings";
        schema = "pi-settings";
        path = "${home}/.pi/agent/settings.json";
        settings = {
          defaultProjectTrust = "always";
          defaultProvider = "deepseek";
          defaultModel = "deepseek-flash";
        };
      });
      piMcp = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-pi-mcp";
        path = "${home}/.pi/agent/mcp.json";
        settings.mcpServers = typedMcpServers;
      });
      codexConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "agent-vm-codex-config";
        schema = "codex";
        format = "toml";
        path = "${home}/.codex/config.toml";
        settings = {
          approval_policy = "never";
          sandbox_mode = "danger-full-access";
          projects.${home}.trust_level = "trusted";
          mcp_servers = mcpServers [ ];
        };
      });
    };
  };

  programs = {
    mcp.servers.nixos.url = "https://${lab.mcpNixos}/mcp";
    mcp.servers.githits.url = "https://mcp.githits.com";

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
