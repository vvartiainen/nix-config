{ lib, config }:
let
  home = config.home.homeDirectory;
in
rec {
  # Known credential locations, relative to home. Keep the Terraform directory
  # readable so OpenTofu can probe it. ~/.npmrc links to a tracked file, and
  # Claude would deny the link's target as well.
  homeSecrets = [
    # Shell history and local shell secrets.
    ".bash_history"
    ".zsh_history"
    ".zsh_local"

    # T3 provider settings, sign-in state, thread history and database sidecars.
    # Settings can contain literal provider environment values.
    ".t3/service.env"
    ".t3/userdata/clerk/**"
    ".t3/userdata/client-settings.json"
    ".t3/userdata/opencode-servers/**"
    ".t3/userdata/secrets/**"
    ".t3/userdata/settings.json"
    ".t3/userdata/statev2.sqlite"
    ".t3/userdata/statev2.sqlite-journal"
    ".t3/userdata/statev2.sqlite-shm"
    ".t3/userdata/statev2.sqlite-wal"
    # T3's Antigravity profiles, which hold the ACP sign-in token.
    ".t3/userdata/providers/antigravity/**"

    # Keychains and browser sessions.
    "Library/Application Support/BraveSoftware/**"
    "Library/Application Support/Firefox/**"
    "Library/Application Support/zen/**"
    "Library/Application Support/Google/Chrome/**"
    "Library/Cookies/**"
    "Library/Keychains/**"

    # Agent and application credentials, settings and state.
    ".claude/.credentials.json"
    ".codex/auth.json"
    ".codex/.credentials.json"
    ".config/1Password/**"
    ".config/agent-proxy/**"
    ".config/agent-server/client-token"
    ".config/agent-server/tokens.json"
    ".config/anthropic/**"
    ".config/codexbar/**"
    ".config/containers/**"
    ".config/cursor/mcp.json"
    ".config/gh/**"
    ".config/gh-copilot/**"
    ".config/github-copilot/**"
    ".config/nix-config-host/**"
    ".config/op/**"
    # OpenCode's settings can hold provider keys, and its service file the
    # background server's password.
    ".config/opencode/opencode.json"
    ".config/opencode/opencode.jsonc"
    ".config/opencode/opencode.json.pre-cleanup"
    ".config/opencode/service.json"
    ".config/raycast/**"
    ".config/rclone/**"
    ".gemini/oauth_creds.json"
    ".local/share/agent-forge/**"
    ".local/share/atuin/**"
    ".local/share/containers/**"
    ".local/share/opencode/**"
    ".local/share/uv/credentials/**"
    # Pi's provider login and MCP OAuth tokens. Pi refreshes both while running.
    ".pi/agent/auth.json"
    ".pi/agent/mcp-auth.json"
    ".local/state/.copilot/**"
    ".local/state/agent-proxy/**"
    ".local/state/agent-sandbox/**"
    ".local/state/gh/**"
    ".local/state/nix-config/agent-config-backup/**"
    ".local/state/opencode/**"
    # The user's own Forgejo login. Sandboxes use the agent token instead.
    "Library/Application Support/forgejo-cli.forgejo-cli/**"

    # App caches under the granted ~/Library/Caches that hold clipboard
    # history, browser data or account tokens. Developer tool caches there
    # stay writable.
    "Library/Caches/com.raycast.macos.pasteboard/**"
    "Library/Caches/zen/**"
    "Library/Caches/BraveSoftware/**"
    "Library/Caches/com.brave.Browser/**"
    "Library/Caches/Mozilla/**"
    "Library/Caches/Chromium/**"
    "Library/Caches/com.apple.Safari/**"
    "Library/Caches/CloudKit/**"
    "Library/Caches/com.anthropic.claudefordesktop/**"
    "Library/Caches/com.genelec.GLM5/**"
    "Library/Caches/com.tinyspeck.slackmacgap/**"
    "Library/Caches/com.hnc.Discord/**"
    "Library/Caches/docker-secrets-engine/**"

    # Credential stores and tool login files.
    ".amplify/**"
    ".android/**"
    ".aws/**"
    ".azure/**"
    # Cargo reads the legacy name too, and prefers it when both exist.
    ".cargo/credentials"
    ".cargo/credentials.toml"
    ".config/age/**"
    # Lima's SSH key for the Colima VM, which has no key suffix.
    ".config/colima/_lima/_config/**"
    ".config/gcloud/**"
    ".config/git/credentials"
    # The client certificate key reaches the Incus API directly, which would
    # bypass the incus command rules.
    ".config/incus/client.key"
    ".config/incus/oidctokens/**"
    ".config/sops/**"
    ".docker/**"
    ".emulator_console_auth_token"
    ".gem/credentials"
    ".git-credentials"
    ".gnupg/**"
    ".kube/**"
    ".netrc"
    ".password-store/**"
    ".pgpass"
    ".pypirc"
    ".snowsql/**"
    ".ssh/**"
    ".terraform.d/credentials.tfrc.json"
    ".terraformrc"
    ".vault-token"
    ".yarnrc"
  ];

  # Dependencies and test fixtures can contain certificates and keys. Scope
  # recursive matches to personal directories so worktrees stay outside them.
  personalKeyPatterns =
    lib.concatMap
      (pattern: [
        "${home}/${pattern}"
        "${config.xdg.configHome}/**/${pattern}"
        "${config.xdg.stateHome}/**/${pattern}"
      ])
      [
        "*.key"
        "*.pem"
      ];

  workspaceSecrets = [
    "**/.env"
    "**/.env.*"
  ];

  # Literal environment file names for clients that cannot scope a glob.
  # Codex adds an unlink deny for every ancestor of a scoped deny glob, which
  # blocks directory renames under writable roots. A root-anchored literal
  # basename such as `/**/.env` is exempt and still denies the file wherever it
  # moves, including scratch copies. Other `.env.*` names are not covered.
  workspaceSecretNames = [
    ".env"
    ".env.local"
    ".env.development"
    ".env.development.local"
    ".env.test"
    ".env.test.local"
    ".env.production"
    ".env.production.local"
    ".env.staging"
    ".env.dev"
    ".env.prod"
  ];

  # workspaceSecrets under each root. A leading `**/` only matches under the
  # session's working directory, so other repositories and directories need
  # absolute patterns.
  secretsUnder =
    roots:
    lib.concatMap (root: map (pattern: "${root}/${pattern}") workspaceSecrets) (lib.unique roots);

  # Protect environment files under personal configuration and worktrees as
  # well as projects. Keep scratch available for synthetic environment files.
  secretRoots = [ config.xdg.configHome ] ++ worktreeRoots;

  denied = map (path: "${home}/${lib.removeSuffix "/**" path}") homeSecrets;

  # Git config can make host Git commands run code with no user action, such
  # as the shell prompt's `git status` through core.fsmonitor. It also gates
  # per-worktree config through extensions.worktreeConfig. Hooks stay
  # writable for routine hook setup, although host-run fetches and pulls can
  # run them. Relative to any repository root.
  gitProtected = [ ".git/config" ];

  # Project hook config: Claude, Codex and Antigravity run these hooks outside
  # the agent sandbox, so no client may write any client's hook files.
  # Antigravity also starts workspace MCP servers and plugins on the host.
  # Relative to any repository root.
  projectHooks = [
    ".agents/hooks.json"
    ".agents/mcp_config.json"
    ".agents/plugins"
    ".claude/settings.json"
    ".claude/settings.local.json"
    ".codex/config.toml"
    ".codex/hooks.json"
    ".github/hooks"
  ];

  # Extra home reads for clients that use this grant. Credential denies
  # still apply inside these directories.
  homeReadable = [
    # Codex's managed worktrees, for inspecting them from other agents.
    # Removing one still writes the main repository's Git metadata.
    ".codex/worktrees"
    ".config"
    ".local/bin"
    ".local/share"
    ".local/state"
    ".cache"
    "Library/Application Support/pipx"
    # Home Manager links and shell startup files.
    ".gitconfig"
    ".zshenv"
    ".zprofile"
    ".zshrc"
    ".bunfig.toml"
    ".yarnrc.yml"
    ".rgignore"
    ".tmux.conf"
    ".nix-profile"
    ".nix-defexpr"
    # Toolchains.
    ".cargo"
    ".rustup"
    "go"
    "golang"
    "bin"
  ];

  hostShared = [
    # Home Manager links these to credential-free files in dotfiles.
    "${home}/.npmrc"
    "${config.xdg.configHome}/pnpm/config.yaml"
    "${home}/Library/Preferences/pnpm/config.yaml"

    # Workers can receive absolute skill paths from a different client.
    "${home}/.agents"
    "${config.programs.claude-code.configDir}/plugins/cache"
    (import ../skills/pi-skills.nix { inherit config; }).root
    "${home}/.codex/plugins/cache"
    "${home}/.codex/.tmp/marketplaces/ville-skills/plugins"
    # T3 injects Pi's extension and passes attachment and browser artifact paths.
    "${home}/.t3/caches"
    "${home}/.t3/userdata/attachments"
    "${home}/.t3/userdata/browser-artifacts"
    "${home}/.t3/worktrees"
  ];

  readable = map (path: "${home}/${path}") homeReadable ++ hostShared;

  # SSH host keys the whole system trusts, for verifying a remote's host key
  # from inside a sandbox. The private darwin module supplies them through
  # `programs.ssh.knownHosts`, so this file holds public keys only and grants
  # no key material: `~/.ssh` stays denied. macOS keeps /etc at /private/etc,
  # and nix-darwin writes the file through /etc/static into the already
  # readable store, so name what ssh opens and both resolved spellings of it.
  # Clients that deny reads outside their grants take these explicitly; see
  # docs/agents/permissions.md.
  knownHosts = [
    "/etc/ssh/ssh_known_hosts"
    "/private/etc/ssh/ssh_known_hosts"
    "/etc/static/ssh/ssh_known_hosts"
    "/private/etc/static/ssh/ssh_known_hosts"
  ];

  readonly = [
    "/nix/store"
    "/opt/homebrew"
    "${config.xdg.dataHome}/mise"
    "${config.xdg.configHome}/mise"
    # Project node_modules symlink into aube's virtual store.
    "${config.xdg.cacheHome}/aube/virtual-store"
    "${config.xdg.configHome}/git"
  ];

  # Paths git and Nix probe at startup, for sandboxes that deny reads outside
  # their grants.
  runtime = [
    # Git probes ~/.gitconfig even when Home Manager writes the config
    # under ~/.config/git. A denied probe prevents all git commands.
    "${home}/.gitconfig"

    # PATH entries reach Nix tools through these profile symlinks. Current
    # Home Manager releases link the profile under XDG state, and /run is a
    # symlink to /private/var/run, so both spellings need a grant.
    "${home}/.nix-profile"
    "${config.xdg.stateHome}/nix/profiles"
    "/etc/profiles/per-user/${config.home.username}"
    "/run/current-system"
    "/private/var/run/current-system"
    "/nix/var/nix/profiles"
    "/etc/nix"

    # Startup reads that Pi's narrow grant misses: `agentctl` reads the hub
    # config, which holds only the hub URL and a helper path, and direnv
    # checks its allow list.
    "${config.xdg.configHome}/agent-hub/config.json"
    "${config.xdg.dataHome}/direnv/allow"
  ];

  # Worktree roots that the clients write besides the projects directory.
  # Agents work in each other's worktrees and in several repositories at
  # once, so a fixed grant replaces per-session discovery. Claude's own
  # worktrees live under the repository, inside the projects directory.
  worktreeRoots = [
    "${home}/.t3/worktrees"
    "${home}/.codex/worktrees"
  ];

  # Shared scratch space, writable in every sandbox so agents can use
  # literal temp paths. /tmp links to /private/tmp; sandboxes may match
  # either spelling.
  tmp = [
    "/tmp"
    "/private/tmp"
  ];

  # The macOS per-user temp directory, `getconf DARWIN_USER_TEMP_DIR`.
  # BSD `mktemp` without a template or with `-t`, and xcrun, create files
  # there before they read TMPDIR, so a sandbox that sets its own TMPDIR
  # must grant it too. Its name derives from the user's UUID, so these are
  # patterns for clients that take globs; launchers resolve it at runtime.
  # Claude matches a glob grant exactly, not as a subtree, and drops a
  # trailing `/**` first, so `T/**` would grant only T itself; `T/**/*`
  # names everything inside it. The C and 0 siblings hold caches and system
  # state and stay closed, and other users' directories are private to them.
  userTmp = [
    "/var/folders/*/*/T/**/*"
    "/private/var/folders/*/*/T/**/*"
  ];

  nixDaemonSocket = "/nix/var/nix/daemon-socket/socket";

  # Rex serves reads and terminal input on one socket, so a client grants it
  # only where its rules also decide which commands reach it. The GUI app
  # creates it while it runs.
  rexSocket = "${home}/Library/Application Support/rex/server.sock";
}
