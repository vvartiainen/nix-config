{ lib, config }:
let
  home = config.home.homeDirectory;
in
rec {
  # Relative to home. Do not add all of `.terraform.d` (OpenTofu probes it) or `.npmrc`
  # (Claude would also deny the tracked file it links to).
  homeSecrets = [
    ".bash_history"
    ".zsh_history"
    ".zsh_local"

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
    ".t3/userdata/providers/antigravity/**"

    "Library/Application Support/BraveSoftware/**"
    "Library/Application Support/Firefox/**"
    "Library/Application Support/zen/**"
    "Library/Application Support/Google/Chrome/**"
    "Library/Cookies/**"
    "Library/Keychains/**"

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
    ".pi/agent/auth.json"
    ".pi/agent/mcp-auth.json"
    ".local/state/.copilot/**"
    ".local/state/agent-proxy/**"
    ".local/state/agent-sandbox/**"
    ".local/state/gh/**"
    ".local/state/nix-config/agent-config-backup/**"
    ".local/state/opencode/**"
    "Library/Application Support/forgejo-cli.forgejo-cli/**"

    # These sit under the granted ~/Library/Caches and hold clipboard, browser data or tokens.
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

    ".amplify/**"
    ".android/**"
    ".aws/**"
    ".azure/**"
    # Cargo reads the legacy name too, and prefers it.
    ".cargo/credentials"
    ".cargo/credentials.toml"
    ".config/age/**"
    # Lima's SSH key for the Colima VM has no key suffix.
    ".config/colima/_lima/_config/**"
    ".config/gcloud/**"
    ".config/git/credentials"
    # This key reaches the Incus API directly, bypassing the incus command rules.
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

  # Personal directories only: project fixtures contain certificates and keys.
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

  # Codex blocks directory renames under recursive denies: keep these out of projects and scratch.
  personalEnvPatterns =
    lib.concatMap
      (name: [
        "${home}/${name}"
        "${config.xdg.configHome}/**/${name}"
        "${config.xdg.stateHome}/**/${name}"
        "${config.xdg.dataHome}/**/${name}"
      ])
      [
        ".env"
        ".env.*"
      ];

  denied = map (path: "${home}/${lib.removeSuffix "/**" path}") homeSecrets;

  # Git config can make host Git commands run code (core.fsmonitor).
  # Paths are relative to any repository root.
  gitProtected = [ ".git/config" ];

  # Credential denies must still apply inside these directories.
  homeReadable = [
    ".codex/worktrees"
    ".config"
    ".local/bin"
    ".local/share"
    ".local/state"
    ".cache"
    "Library/Application Support/pipx"
    ".gitconfig"
    ".zshenv"
    ".zprofile"
    ".zshrc"
    ".nix-profile"
    ".nix-defexpr"
    ".cargo"
    ".rustup"
    "go"
    "golang"
    "bin"
  ];

  # Only links to credential-free dotfiles belong here.
  dotfileLinks = [
    "${home}/.bunfig.toml"
    "${home}/.npmrc"
    "${home}/.rgignore"
    "${home}/.tmux.conf"
    "${home}/.yarnrc.yml"
    "${config.xdg.configHome}/pnpm/config.yaml"
    "${home}/Library/Preferences/pnpm/config.yaml"
  ];

  hostShared = dotfileLinks ++ [
    "${home}/.agents"
    "${config.programs.claude-code.configDir}/plugins/cache"
    (import ../skills/pi-skills.nix { inherit config; }).root
    "${home}/.codex/plugins/cache"
    "${home}/.codex/.tmp/marketplaces/ville-skills/plugins"
    "${home}/.t3/caches"
    "${home}/.t3/userdata/attachments"
    "${home}/.t3/userdata/browser-artifacts"
    "${home}/.t3/worktrees"
  ];

  readable = map (path: "${home}/${path}") homeReadable ++ hostShared;

  # Public host keys only; `~/.ssh` stays denied. These are symlinks into the store,
  # so every spelling is named.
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
    "${config.xdg.cacheHome}/aube/virtual-store"
    "${config.xdg.configHome}/git"
  ];

  caBundle = "/etc/ssl/certs/agent-ca-bundle.crt";

  runtime = [
    # A denied ~/.gitconfig probe breaks every git command.
    "${home}/.gitconfig"

    "${home}/.nix-profile"
    "${config.xdg.stateHome}/nix/profiles"
    "/etc/profiles/per-user/${config.home.username}"
    "/run/current-system"
    "/private/var/run/current-system"
    "/nix/var/nix/profiles"
    "/etc/nix"

    caBundle
    "/private${caBundle}"
    "/etc/static/ssl/certs/agent-ca-bundle.crt"
    "/private/etc/static/ssl/certs/agent-ca-bundle.crt"

    "${config.xdg.configHome}/agent-hub/config.json"
    "${config.xdg.dataHome}/direnv/allow"
  ];

  worktreeRoots = [
    "${home}/.t3/worktrees"
    "${home}/.codex/worktrees"
  ];

  tmp = [
    "/tmp"
    "/private/tmp"
  ];

  # Claude drops a trailing `/**` and matches globs exactly, so end with `/**/*`.
  # The sibling C and 0 directories stay closed.
  userTmp = [
    "/var/folders/*/*/T/**/*"
    "/private/var/folders/*/*/T/**/*"
  ];

  nixDaemonSocket = "/nix/var/nix/daemon-socket/socket";
}
