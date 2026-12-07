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
  permissions = import ../../shared/permissions.nix { inherit lib config; };
  dotfiles = (import ../../../../link-dotfiles.nix { inherit lib config repoRoot; }).root;
  instructions = import ../../shared/instructions.nix { inherit agentModelsMarkdown; };
  inherit (permissions)
    commands
    paths
    network
    caches
    state
    sandboxEnv
    ;

  commandString = lib.concatStringsSep " ";

  # Writable like Claude, Codex and Pi: the projects directory and the T3 and
  # Codex worktree roots, so commits in another repository's worktree work.
  codeRoots = [ (builtins.dirOf repoRoot) ] ++ paths.worktreeRoots;

  # Copilot has no config file setting for tool rules or file tool paths,
  # only the `--allow-tool` / `--deny-tool` / `--add-dir` CLI flags.
  # Deny rules win over allow rules, so a broad allow cannot leave reviewed
  # commands asking. Exclude any prefix that would also approve a reviewed
  # operation, notably `just switch`. Keep `just` recipes scoped.
  sandboxedDevelopment = lib.filter (
    cmd: !(lib.any (review: lib.take (lib.length cmd) review == cmd) commands.review)
  ) commands.development;
  # Copilot is used with GitHub only.
  forgeReads = lib.filter (cmd: lib.head cmd != "fj") commands.hostReads;
  toolPermissions = {
    # Copilot has no per-command ask override for a blanket shell grant.
    # Keep host control, arbitrary runners and wrappers subject to approval.
    allowTools =
      map (cmd: "shell(${commandString cmd}:*)") (
        commands.inspection ++ sandboxedDevelopment ++ forgeReads ++ commands.hostInspection
      )
      ++ map (cmd: "shell(${commandString cmd})") (commands.exact ++ commands.hostExact)
      # Routine like `git fetch`, which the others also run unprompted.
      ++ [
        "shell(git ls-remote:*)"
        "write"
      ];
    # A relative write() path matches trailing components in any directory.
    denyTools =
      map (cmd: "shell(${commandString cmd}:*)") commands.denied
      ++ [ "write(.env)" ]
      # Globs work in write().
      ++ map (path: "write(**/${path})") paths.gitProtected
      # Dotfiles linked live into the home directory; the sandbox keeps them
      # read-only too.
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
      ]) paths.workspaceSecrets;
    # Reads there need no path prompt, like Claude's Read(//nix/store/**).
    # File tools follow the sandbox policy on a best-effort basis; shell
    # writes to these paths remain blocked by the OS sandbox.
    # Added dirs also load repo settings, skills and agents; Homebrew's git
    # checkout ships a .claude/settings.json Stop hook (`brew lgtm`), so it
    # only gets the sandbox read grant.
    addDirs = lib.remove "/opt/homebrew" paths.readonly;
  };

  # Copilot CLI stores user-editable settings in settings.json and rewrites
  # that file in place. A home-manager symlink into the Nix store gets
  # replaced on the first CLI settings change, so keep the file writable and
  # merge Nix settings on activation instead.
  #
  # The home-manager `settings` option still writes config.json, which the CLI
  # now treats as runtime state (auth, plugins) and must remain writable.
  settings = {
    model = "claude-opus-5.5";
    effortLevel = "medium";
    memory = false;
    # Local sandboxing is experimental. PATH dirs are auto-granted read-only,
    # but Nix binaries resolve into the store and mise shims into XDG dirs.
    experimental = true;
    sandbox = {
      enabled = true;
      userPolicy.filesystem = {
        # Copilot resolves symlinks and fails to start a sandbox on a dangling
        # one. ~/.nix-profile dangles when packages live in the per-user
        # profile; its target under XDG state is granted on its own.
        readonlyPaths = lib.unique (
          lib.subtractLists ([ "${config.home.homeDirectory}/.nix-profile" ] ++ codeRoots) (
            paths.readonly ++ paths.runtime ++ paths.readable
          )
          ++ [
            "${config.programs.github-copilot-cli.configDir}/hooks"
          ]
          # Dotfiles linked live from the checkout inside the writable projects.
          ++ [ dotfiles ]
        );
        # Connecting to a socket needs write. Nix builds run unprivileged
        # through the daemon, outside the agent sandbox.
        readwritePaths = [ paths.nixDaemonSocket ]
        ++ codeRoots
        # allowDevToolAccess grants a moved cache instead of its default
        # location, but only to its own ecosystem; mise has none.
        ++ caches.writePaths
        ++ caches.writeFiles
        ++ state.writePaths
        ++ paths.tmp;
        deniedPaths = paths.denied ++ paths.workspaceSecrets;
        clearPolicyOnExit = true;
      };
      # Like Claude, Codex and Pi: no host list, loopback open for dev servers,
      # and the LAN reachable. Rex and the other host-control services use
      # UNIX sockets, which a network setting does not grant; Copilot opens a
      # socket only through a readwritePaths entry.
      userPolicy.network = {
        allowOutbound = true;
        allowLocalNetwork = true;
      };
      # Git fetches, pulls and approved pushes to GitHub use HTTPS with a
      # masked token (see gitConfig). `git push` asks: it has no allow rule.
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
    allowedUrls = network.fetch;
    # Keep built-in skills off; custom skills are managed outside Nix.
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

  lspSettings = {
    lspServers.typescript = {
      # Generated package path works without mise activation or shim access.
      command = lib.getExe pkgs.typescript;
      args = [
        "--lsp"
        "--stdio"
      ];
      fileExtensions = {
        ".ts" = "typescript";
        ".tsx" = "typescriptreact";
        ".js" = "javascript";
        ".jsx" = "javascriptreact";
        ".mjs" = "javascript";
        ".cjs" = "javascript";
        ".mts" = "typescript";
        ".cts" = "typescript";
      };
    };
  };
  permissionSettings.locations.${repoRoot}.tool_approvals = [ { kind = "read"; } ];

  # Copilot reads tool rules only from CLI flags.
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

  # The sandbox sends every connection through Copilot's HTTP proxy, so SSH
  # remotes cannot connect. Send GitHub SSH remotes over HTTPS instead, where
  # `sandbox.auth.git` has the proxy add the token and git sees only a
  # placeholder. Keep the user's config, as Pi does for the forge.
  gitConfig = pkgs.writeText "copilot.gitconfig" ''
    [include]
      path = "${config.home.homeDirectory}/.config/git/config"
    [url "https://github.com/"]
      insteadOf = git@github.com:
      insteadOf = ssh://git@github.com/
  '';

  # PATH stays untouched: the env reaches the whole Copilot process, including
  # commands it runs on the host outside its sandbox, where a binary planted in
  # the agents' bin directory could be found by name. Tools there run by full
  # path.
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
    # Generate the shell completions missing from the upstream package.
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

  # The flags break subcommands, so only add them when starting a session.
  # Sessions also get the agent caches and Git config; Copilot has no env
  # setting.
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
      settings = lspSettings;
    }
    + mergeConfig {
      name = "github-copilot-cli-permissions";
      path = "${config.programs.github-copilot-cli.configDir}/permissions-config.json";
      settings = permissionSettings;
    }
  );
}
