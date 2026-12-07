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
    # The user's normal caches and tool install directories, so sandboxed
    # tools use their defaults. A poisoned cache could reach a later
    # unsandboxed run; that needs an agent that already acts maliciously.
    writePaths = [
      config.xdg.cacheHome
      "${home}/Library/Caches"
      # GOPATH (module cache and go install), Cargo's registry and installs,
      # and the npm and pnpm stores.
      "${home}/golang"
      "${home}/.cargo"
      "${home}/.npm"
      "${home}/Library/pnpm"

      # Paths used by uv tool install, mise install and pipx.
      "${home}/.local/bin"
      "${config.xdg.dataHome}/uv"
      "${config.xdg.dataHome}/mise"
      "${config.xdg.stateHome}/mise"
      "${home}/Library/Application Support/pipx"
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
