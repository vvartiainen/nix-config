{ lib, config }:
let
  home = config.home.homeDirectory;
  cacheRoot = "${config.xdg.cacheHome}/agents";
  pluginSocketDir = "${cacheRoot}/tofu";
in
{
  # Each client renders these rules in its own permission format.
  commands = import ./command-permissions.nix { inherit lib config; };
  paths = import ./filesystem-permissions.nix { inherit lib config; };

  network = {
    # Domains the agents may fetch pages from.
    fetch = [
      "github.com"
      "*.github.com"
      "*.githubusercontent.com"
      "github.io"
      "*.github.io"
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

    # Package downloads and routine GitHub source/API access. This is a host
    # boundary, not an upload filter: an allowed API can receive workspace
    # data, including with attacker-supplied credentials. The npm registry
    # serves both package downloads and publishing.
    sandbox = [
      # Exact hosts only, no wildcards.
      "api.github.com"
      "raw.githubusercontent.com"
      # Nix's global flake registry, fetched to resolve `nixpkgs#…`.
      "channels.nixos.org"
      # The Rex flake input's tarball, fetched by flake evaluation.
      "pkgs.superlogical.com"
      # Exact Rex tarball redirect target (Vercel Blob).
      "wthziax2yejsqc4k.public.blob.vercel-storage.com"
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
      # JSON schemas; json.schemastore.org redirects to www.
      "json.schemastore.org"
      "www.schemastore.org"
    ];
  };

  # Agents use one writable cache root. Normal user caches stay read-only
  # in the sandbox and remain available from the user's own shell. User tool
  # install directories are writable so `go install`, `uv tool install`,
  # `pipx install` and `mise install` work inside the sandbox.
  caches = {
    writePaths = [
      cacheRoot
      "${home}/golang/bin"
      "${home}/.local/bin"
      "${config.xdg.dataHome}/uv"
      "${config.xdg.dataHome}/mise"
      "${config.xdg.stateHome}/mise"
      "${home}/Library/Application Support/pipx"
      "${config.xdg.cacheHome}/python"
    ];
    socketDirs = [ pluginSocketDir ];
  };

  sandboxEnv = {
    CARGO_HOME = "${cacheRoot}/cargo";
    GOCACHE = "${cacheRoot}/go/build";
    GOMODCACHE = "${cacheRoot}/go/mod";
    HOMEBREW_CACHE = "${cacheRoot}/homebrew";
    MISE_CACHE_DIR = "${cacheRoot}/mise";
    NIX_CACHE_HOME = "${cacheRoot}/nix";
    XDG_CACHE_HOME = "${cacheRoot}/xdg";
    npm_config_cache = "${cacheRoot}/npm";

    # Only this subdirectory is granted for OpenTofu/Terraform plugin sockets.
    PLUGIN_UNIX_SOCKET_DIR = pluginSocketDir;
    # Go TLS verification needs a readable CA bundle in the sandbox.
    SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
    CHECKPOINT_DISABLE = "1";
    NVIM_LOG_FILE = "/dev/null";
    # Branch creation can run without writing protected Git config.
    GIT_CONFIG_COUNT = "1";
    GIT_CONFIG_KEY_0 = "branch.autoSetupMerge";
    GIT_CONFIG_VALUE_0 = "false";
  };
}
