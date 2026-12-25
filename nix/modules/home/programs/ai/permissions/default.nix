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
  # so host tools can tell agent sessions apart.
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

  # A command as the one string that permission rules match against.
  commandString = cmd: builtins.unsafeDiscardStringContext (lib.concatStringsSep " " cmd);
  # Commands named by a path with spaces, e.g. Rex's app-bundled CLI, also
  # appear quoted or escaped; `?` stands for either quote.
  spellings =
    exe:
    [ exe ]
    ++ lib.optionals (lib.hasInfix " " exe) [
      "?${exe}?"
      (lib.replaceStrings [ " " ] [ "\\ " ] exe)
    ];
  # T3 Code's irreversible tools ask in every client that cannot rely on
  # T3's own prompt. T3 names the server it injects; both spellings are covered.
  t3Code = {
    servers = [
      "t3-code"
      "t3_code"
    ];
    irreversibleTools = [
      "create_issue"
      "comment_on_issue"
      "set_issue_state"
      "pull_request_create"
      "pull_request_update"
      "pull_request_review"
      "pull_request_respond"
      "pull_request_merge"
      "t3_project_delete"
    ];
  };

  # Where the agents may write code: the projects and every worktree root.
  codeRoots = [ projects ] ++ paths.worktreeRoots;
  # The live-linked dotfiles, the same root link-dotfiles.nix links from.
  dotfiles = (import ../../../../../lib/link-dotfiles.nix { inherit lib config repoRoot; }).root;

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
      # The managed pnpm store and the macOS default for older clients.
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

  sandboxEnv = {
    ${agentSessionMarker.name} = agentSessionMarker.value;
    PLUGIN_UNIX_SOCKET_DIR = pluginSocketDir;
    # Go TLS verification needs a readable CA bundle in the sandbox. macOS's
    # curl reads this too; see modules/darwin/agent-ca-bundle.nix.
    SSL_CERT_FILE = paths.caBundle;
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
