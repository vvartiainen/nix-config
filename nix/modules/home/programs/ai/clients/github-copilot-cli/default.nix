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
  developerServers = import ../../mcp/developer-servers.nix { inherit lib pkgs; };
  permissions = import ../../permissions { inherit lib config repoRoot; };
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  inherit (permissions)
    commands
    dotfiles
    codeRoots
    paths
    caches
    sandboxEnv
    ;

  allowed = import ./allowed-commands.nix { inherit lib; };

  commandString = lib.concatStringsSep " ";

  # Copilot has no ask rule that overrides an allow, so drop prefixes that would
  # approve a reviewed command.
  sandboxedDevelopment = lib.filter (
    cmd: !(lib.any (review: lib.take (lib.length cmd) review == cmd) commands.review)
  ) allowed.development;
  forgeReads = lib.filter (cmd: lib.head cmd != "fj") commands.hostReads;
  toolPermissions = {
    # No blanket shell grant: host control and arbitrary runners stay subject to approval.
    allowTools =
      map (cmd: "shell(${commandString cmd}:*)") (
        allowed.inspection ++ sandboxedDevelopment ++ forgeReads ++ commands.hostInspection
      )
      ++ map (cmd: "shell(${commandString cmd})") (commands.exact ++ commands.hostExact)
      ++ [
        "shell(git ls-remote:*)"
        "write"
      ];
    # A relative write() path matches trailing components in any directory.
    denyTools =
      map (cmd: "shell(${commandString cmd}:*)") commands.denied
      ++ map (cmd: "shell(${commandString cmd})") commands.deniedExact
      ++ [ "write(.env)" ]
      ++ map (path: "write(**/${path})") paths.gitProtected
      ++ [
        "write(${dotfiles})"
        "write(${dotfiles}/**)"
      ]
      ++ lib.concatMap (path: [
        "read(${path})"
        "read(${path}/**)"
        "write(${path})"
        "write(${path}/**)"
      ]) paths.denied
      ++ lib.concatMap (pattern: [
        "read(${pattern})"
        "write(${pattern})"
      ]) (paths.workspaceSecrets ++ paths.personalKeyPatterns);
    # Added dirs also load repo settings and hooks, and Homebrew's checkout ships a
    # Stop hook, so it is left out.
    addDirs = lib.remove "/opt/homebrew" paths.readonly;
  };

  settings = {
    model = "gemini-4-neon";
    effortLevel = "medium";
    memory = false;
    experimental = true;
    sandbox = {
      enabled = true;
      userPolicy.filesystem = {
        # Copilot fails to start a sandbox on a dangling symlink, as ~/.nix-profile can be.
        readonlyPaths = lib.unique (
          lib.subtractLists ([ "${config.home.homeDirectory}/.nix-profile" ] ++ codeRoots) (
            paths.readonly ++ paths.runtime ++ paths.readable
          )
          ++ [
            "${config.programs.github-copilot-cli.configDir}/hooks"
          ]
          ++ [ dotfiles ]
        );
        # Connecting to a socket needs write.
        readwritePaths = [
          paths.nixDaemonSocket
        ]
        ++ config.agentMcp.gatewaySockets
        ++ lib.optional (config.agentMcp.hookSockets ? copilot) config.agentMcp.hookSockets.copilot
        ++ codeRoots
        ++ caches.writePaths
        ++ caches.writeFiles
        ++ paths.tmp;
        # Copilot runs no sandboxed command once a denied glob matches over 100 paths,
        # so personal key globs are left to --deny-tool.
        deniedPaths = paths.denied ++ paths.workspaceSecrets;
        clearPolicyOnExit = true;
      };
      # Host-control services use UNIX sockets, which only a readwritePaths entry opens.
      userPolicy.network = {
        allowOutbound = true;
        allowLocalNetwork = true;
      };
      auth.git = true;
    };
    footer = {
      showModelEffort = true;
      showDirectory = true;
      showBranch = true;
      showContextWindow = true;
      showQuota = true;
      showAgent = true;
      showCodeChanges = false;
      showUsername = false;
      showCustom = true;
    };
    includeCoAuthoredBy = false;
    allowedUrls = allowed.fetch;
    disabledSkills = [
      "customize-cloud-agent"
      "github-pr-media"
    ];
    theme = "github";
    beep = true;
    notifications = true;
    scrollbar = true;
    voice.enabled = false;
  };

  permissionSettings.locations.${repoRoot}.tool_approvals = [ { kind = "read"; } ];

  toolFlags = [
    "--disable-builtin-mcps"
    "--sandbox"
  ]
  ++ lib.concatMap (tool: [
    "--allow-tool"
    tool
  ]) toolPermissions.allowTools
  ++ lib.concatMap (tool: [
    "--deny-tool"
    tool
  ]) toolPermissions.denyTools
  ++ lib.concatMap (dir: [
    "--add-dir"
    dir
  ]) toolPermissions.addDirs;

  # SSH cannot pass the sandbox proxy, which adds the token over HTTPS.
  gitConfig = pkgs.writeText "copilot.gitconfig" ''
    [include]
      path = "${config.home.homeDirectory}/.config/git/config"
    [url "https://github.com/"]
      insteadOf = git@github.com:
      insteadOf = ssh://git@github.com/
  '';

  cacheEnv = lib.concatStringsSep " " (
    lib.mapAttrsToList (name: value: "${name}=${lib.escapeShellArg value}") (
      sandboxEnv // { GIT_CONFIG_GLOBAL = "${gitConfig}"; }
    )
  );
in
{
  programs.github-copilot-cli = {
    enable = true;
    context = instructions.text;
    package = pkgs.github-copilot-cli.overrideAttrs (old: {
      nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.installShellFiles ];
      postInstall = old.postInstall + ''
        export HOME="$TMPDIR"
        installShellCompletion --cmd copilot \
          --zsh <("$out"/bin/copilot completion zsh) \
          --bash <("$out"/bin/copilot completion bash) \
          --fish <("$out"/bin/copilot completion fish)
      '';
    });
  };

  # The flags break subcommands.
  programs.zsh.initContent = ''
    copilot() {
      case "$1" in
        app|login|help|init|update|version|workflow|sessions|memories|plugin|mcp|skill|instruction|lsp|sandbox|completion)
          command copilot "$@" ;;
        *)
          ${cacheEnv} command copilot ${lib.escapeShellArgs toolFlags} "$@" ;;
      esac
    }
  '';

  home.activation.githubCopilotCliSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "github-copilot-cli-settings";
      format = "jsonc";
      path = "${config.programs.github-copilot-cli.configDir}/settings.json";
      inherit settings;
    }
    + mergeConfig {
      name = "github-copilot-cli-lsp";
      path = "${config.programs.github-copilot-cli.configDir}/lsp-config.json";
      settings = { inherit (developerServers) lspServers; };
    }
    + mergeConfig {
      name = "github-copilot-cli-mcp";
      path = "${config.programs.github-copilot-cli.configDir}/mcp-config.json";
      settings.mcpServers = lib.mapAttrs (
        _: server:
        lib.hm.mcp.transformMcpServer { inherit server; }
        // {
          type = if server.command != null then "local" else "http";
          tools = [ "*" ];
        }
      ) config.programs.mcp.servers;
    }
    + mergeConfig {
      name = "github-copilot-cli-permissions";
      path = "${config.programs.github-copilot-cli.configDir}/permissions-config.json";
      settings = permissionSettings;
    }
  );
}
