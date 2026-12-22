pkgs:
let
  # The tools of `just fmt`, `just lint`, `just test`, `just check` and the
  # hooks. The packaged test runner (repository-tests.nix) uses them too.
  tools = with pkgs; [
    # Python with the libraries the tests and the agent config validator need.
    (import ./validation/python.nix { inherit pkgs; })
    bash
    betterleaks
    deadnix
    git
    jq
    just
    luajit
    lychee
    nixfmt
    nodejs
    oxfmt
    oxlint
    pnpm
    ruff
    shellcheck
    shfmt
    statix
    stylua
    treefmt
    yamllint
    zsh
  ];
in
pkgs.mkShellNoCC {
  packages = tools;
  passthru = { inherit tools; };
  # Kitty sources for Pyright (see pyrightconfig.json); the Homebrew app only
  # ships compiled modules.
  shellHook = ''
    export NIX_CONFIG_DEV_ROOT="$(pwd -P)"
    # For agent sessions, which take the tools without the rest of the shell.
    export NIX_CONFIG_DEV_TOOLS=${pkgs.lib.makeBinPath tools}
    mkdir -p .direnv
    ln -sfn ${pkgs.kitty.src} .direnv/kitty-src
    if [ -f scripts/git-hooks.sh ] && git rev-parse --show-toplevel >/dev/null 2>&1; then
      bash scripts/git-hooks.sh || echo "Git hooks could not be activated. Run just setup to verify." >&2
    fi
  '';
}
