{
  lib,
  config,
  repoRoot,
}:
let
  home = config.home.homeDirectory;
  cacheRoot = "${config.xdg.cacheHome}/agents";
  pluginSocketDir = "${cacheRoot}/tofu";
  # Set in every agent session, including the commands that run on the host,
  # so host tools can tell agent sessions apart. ssh uses it to offer agents
  # only their own key (agent-ssh.nix).
  agentSessionMarker = {
    name = "NIX_CONFIG_AGENT";
    value = "1";
  };
  paths = import ./filesystem-permissions.nix { inherit lib config; };
  # The projects next to this checkout. Agents may write this directory, so
  # every client fails to evaluate when it would be $HOME or /.
  projects =
    let
      dir = builtins.dirOf repoRoot;
    in
    if lib.hasPrefix "/" dir && dir != "/" && dir != home then
      dir
    else
      throw "repoRoot ${repoRoot}: keep the checkout in a projects directory such as ~/prog, not directly in $HOME or /, since agents may write the directory that holds it.";
in
{
  inherit agentSessionMarker projects paths;

  # Where the agents may write code: the projects and every worktree root.
  codeRoots = [ projects ] ++ paths.worktreeRoots;
  # The live-linked dotfiles, the same root link-dotfiles.nix links from.
  dotfiles = (import ../../../../link-dotfiles.nix { inherit lib config repoRoot; }).root;

  commands = import ./command-permissions.nix { inherit lib config; };

  caches = {
    # Grant dependency caches without granting the binaries and shims that
    # host commands use, even when they share a parent directory.
    writePaths = [
      config.xdg.cacheHome
      "${home}/Library/Caches"
      "${home}/golang/pkg"
      "${home}/.cargo/registry"
      "${home}/.cargo/git"
      "${home}/.npm"
      # pnpm uses the XDG store where XDG_DATA_HOME is set, and the macOS
      # default below where it is not.
      "${config.xdg.dataHome}/pnpm/store"
      "${home}/Library/pnpm/store"
    ];
    # Cargo's cache locks and last-use database sit beside its `bin`, so they
    # are granted one file at a time.
    writeFiles = map (name: "${home}/.cargo/${name}") [
      ".package-cache"
      ".package-cache-mutate"
      ".global-cache"
      ".global-cache-journal"
    ];
    # OpenTofu and Terraform plugin sockets use a dedicated cache directory.
    socketDirs = [ pluginSocketDir ];
  };

  # Agent-owned state that is not a cache: losing it loses work, and tools
  # read it back in later sessions. Agent Hub keeps its tracker database here,
  # which `agentctl` writes while a hook or the agent records steps and
  # questions. The database has SQLite `-wal` and `-shm` sidecars beside it.
  state = {
    writePaths = [ "${config.xdg.dataHome}/agent-hub" ];
  };

  sandboxEnv = {
    ${agentSessionMarker.name} = agentSessionMarker.value;
    PLUGIN_UNIX_SOCKET_DIR = pluginSocketDir;
    # Go TLS verification needs a readable CA bundle in the sandbox.
    SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
    CHECKPOINT_DISABLE = "1";
    NVIM_LOG_FILE = "/dev/null";
    # Test runs leave no `__pycache__` to clean up afterwards. Pi asks before
    # the `find -exec rm -rf` cleanup agents reach for.
    PYTHONDONTWRITEBYTECODE = "1";
    # Branch creation can run without writing protected Git config.
    GIT_CONFIG_COUNT = "3";
    GIT_CONFIG_KEY_0 = "branch.autoSetupMerge";
    GIT_CONFIG_VALUE_0 = "false";
    # Agent commits and tags stay unsigned, so they never wait on a
    # 1Password signing prompt.
    GIT_CONFIG_KEY_1 = "commit.gpgSign";
    GIT_CONFIG_VALUE_1 = "false";
    GIT_CONFIG_KEY_2 = "tag.gpgSign";
    GIT_CONFIG_VALUE_2 = "false";

    # The mise data directory is read-only, so `mise install` needs the user.
    # Shims and `mise exec` still write state (tracked and trusted configs) on
    # every run and fail with EPERM without a writable state directory.
    MISE_STATE_DIR = "${cacheRoot}/mise-state";
  };
}
