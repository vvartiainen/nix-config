{ lib, config }:
let
  home = config.home.homeDirectory;
  cacheRoot = "${config.xdg.cacheHome}/agents";
  pluginSocketDir = "${cacheRoot}/tofu";
  agentTools = "${config.xdg.dataHome}/agent-tools";
in
{
  # Each client renders these rules in its own permission format.
  commands = import ./command-permissions.nix { inherit lib config; };
  paths = import ./filesystem-permissions.nix { inherit lib config; };

  network = {
    # Domains the agents may fetch pages from.
    fetch = [
      # Source hosting and project sites
      "github.com"
      "*.github.com"
      "*.githubusercontent.com"
      "github.io"
      "*.github.io"

      # Cloud documentation
      "docs.aws.amazon.com"

      # Nix
      "nixos.org"
      "*.nixos.org"
      "nix.dev"
      "noogle.dev"
      "mynixos.com"

      # Tooling
      "mise.jdx.dev"
      "neovim.io"
      "developer.hashicorp.com"
      "registry.terraform.io"
      "opentofu.org"
      "search.opentofu.org"

      # Languages
      "developer.mozilla.org"
      "nodejs.org"
      "www.typescriptlang.org"
      "docs.python.org"
      "docs.rs"
      "pkg.go.dev"

      # Registries
      "www.npmjs.com"
      "registry.npmjs.org"
      "pypi.org"
      "crates.io"

      # Schemas
      "json.schemastore.org"
      "www.schemastore.org"
    ];

    # Exact hosts only. Allowed hosts can also receive workspace data.
    sandbox = [
      # GitHub API and raw source.
      "api.github.com"
      "raw.githubusercontent.com"

      # Nix's global flake registry resolves references such as `nixpkgs#hello`.
      "channels.nixos.org"

      # The Rex flake input's tarball and its Vercel Blob redirect target.
      "pkgs.superlogical.com"
      "wthziax2yejsqc4k.public.blob.vercel-storage.com"

      # Package registries. The npm registry also serves publishing.
      "registry.npmjs.org"
      "npm.pkg.github.com"
      # GitHub Packages can redirect npm tarball downloads here.
      "pkg-npm.githubusercontent.com"
      "pypi.org"
      "files.pythonhosted.org"
      "index.crates.io"
      "static.crates.io"
      "proxy.golang.org"
      "sum.golang.org"

      # mise's version index and tool downloads. Most tools come from GitHub
      # releases, which redirect to the asset hosts; Node and Go use their own.
      "mise-versions.jdx.dev"
      "github.com"
      "codeload.github.com"
      "objects.githubusercontent.com"
      "release-assets.githubusercontent.com"
      "nodejs.org"
      "go.dev"
      "dl.google.com"

      # JSON schemas and the redirect from json.schemastore.org to www.
      "json.schemastore.org"
      "www.schemastore.org"
    ];
  };

  caches = {
    # The user's normal caches and the agents' own tool install directory.
    # Install and shim directories that sit on the user's PATH ahead of the
    # Nix profile stay out, so Cargo and Go get only their cache subdirectories
    # and `~/.cargo/bin` and `~/golang/bin` stay read-only: Claude runs `git fetch`, `gh`, `fj` and `rex-read`
    # outside its sandbox by name, so a binary an agent planted there would be
    # an unprompted sandbox escape, and so would any command the user runs
    # later. `sandboxEnv` points installs at `agentTools` instead; mise installs
    # need the user.
    writePaths = [
      config.xdg.cacheHome
      "${home}/Library/Caches"
      # Go's module cache, Cargo's registry and Git checkouts, and the npm and
      # pnpm stores.
      "${home}/golang/pkg"
      "${home}/.cargo/registry"
      "${home}/.cargo/git"
      "${home}/.npm"
      "${home}/Library/pnpm"
      agentTools
    ];
    # Cargo's cache locks and last-use database sit beside its `bin`, so they
    # are granted one file at a time.
    writeFiles = map (name: "${home}/.cargo/${name}") [
      ".package-cache"
      ".package-cache-mutate"
      ".global-cache"
      ".global-cache-journal"
    ];
    # The agents' install root and the `bin` directory the installs link into.
    inherit agentTools;
    agentBin = "${agentTools}/bin";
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
    PLUGIN_UNIX_SOCKET_DIR = pluginSocketDir;
    # Go TLS verification needs a readable CA bundle in the sandbox.
    SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
    CHECKPOINT_DISABLE = "1";
    NVIM_LOG_FILE = "/dev/null";
    # Branch creation can run without writing protected Git config.
    GIT_CONFIG_COUNT = "1";
    GIT_CONFIG_KEY_0 = "branch.autoSetupMerge";
    GIT_CONFIG_VALUE_0 = "false";

    # Tool installs go to the agents' own directory, not the user's PATH.
    # Agents that cannot extend PATH run these tools by full path.
    CARGO_INSTALL_ROOT = agentTools;
    GOBIN = "${agentTools}/bin";
    UV_TOOL_DIR = "${agentTools}/uv-tools";
    UV_TOOL_BIN_DIR = "${agentTools}/bin";
    UV_PYTHON_BIN_DIR = "${agentTools}/bin";
    # Not `~/.local/share/uv`: Pythons and tools the user installed there are
    # linked from the user's PATH.
    UV_PYTHON_INSTALL_DIR = "${agentTools}/uv-python";
    PIPX_HOME = "${agentTools}/pipx";
    PIPX_BIN_DIR = "${agentTools}/bin";
    PIPX_MAN_DIR = "${agentTools}/share/man";
    # `npm -g` would otherwise write into the mise-managed Node install.
    NPM_CONFIG_PREFIX = agentTools;
    # The mise data directory is read-only, so `mise install` needs the user.
    # Shims and `mise exec` still write state (tracked and trusted configs) on
    # every run and fail with EPERM without a writable state directory.
    MISE_STATE_DIR = "${agentTools}/mise-state";
  };
}
