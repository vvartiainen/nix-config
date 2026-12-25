{
  lib,
  config,
  repoRoot,
}:
let
  home = config.home.homeDirectory;
  cacheRoot = "${config.xdg.cacheHome}/agents";
  pluginSocketDir = "${cacheRoot}/tofu";
  # Host tools use this to tell agent sessions apart.
  agentSessionMarker = {
    name = "NIX_CONFIG_AGENT";
    value = "1";
  };
  paths = import ./filesystem-permissions.nix { inherit lib config; };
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

  commandString = cmd: builtins.unsafeDiscardStringContext (lib.concatStringsSep " " cmd);
  # Paths with spaces also appear quoted or escaped; `?` stands for either quote.
  spellings =
    exe:
    [ exe ]
    ++ lib.optionals (lib.hasInfix " " exe) [
      "?${exe}?"
      (lib.replaceStrings [ " " ] [ "\\ " ] exe)
    ];
  # T3 may inject its server under either spelling.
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

  codeRoots = [ projects ] ++ paths.worktreeRoots;
  dotfiles = (import ../../../../../lib/link-dotfiles.nix { inherit lib config repoRoot; }).root;

  commands = import ./command-permissions.nix { inherit lib config; };

  caches = {
    # Never grant the binaries and shims beside these caches: host commands run them.
    writePaths = [
      config.xdg.cacheHome
      "${home}/Library/Caches"
      "${home}/golang/pkg"
      "${home}/.cargo/registry"
      "${home}/.cargo/git"
      "${home}/.npm"
      "${config.xdg.dataHome}/pnpm/store"
      "${home}/Library/pnpm/store"
    ];
    # Single files: `.cargo/bin` sits beside them.
    writeFiles = map (name: "${home}/.cargo/${name}") [
      ".package-cache"
      ".package-cache-mutate"
      ".global-cache"
      ".global-cache-journal"
    ];
    socketDirs = [ pluginSocketDir ];
  };

  sandboxEnv = {
    ${agentSessionMarker.name} = agentSessionMarker.value;
    PLUGIN_UNIX_SOCKET_DIR = pluginSocketDir;
    SSL_CERT_FILE = paths.caBundle;
    CHECKPOINT_DISABLE = "1";
    NVIM_LOG_FILE = "/dev/null";
    PYTHONDONTWRITEBYTECODE = "1";
    # Branch creation can run without writing protected Git config.
    GIT_CONFIG_COUNT = "3";
    GIT_CONFIG_KEY_0 = "branch.autoSetupMerge";
    GIT_CONFIG_VALUE_0 = "false";
    GIT_CONFIG_KEY_1 = "commit.gpgSign";
    GIT_CONFIG_VALUE_1 = "false";
    GIT_CONFIG_KEY_2 = "tag.gpgSign";
    GIT_CONFIG_VALUE_2 = "false";

    MISE_STATE_DIR = "${cacheRoot}/mise-state";
  };
}
