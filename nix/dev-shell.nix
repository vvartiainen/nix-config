pkgs:
let
  tools = with pkgs; [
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
  shellHook = ''
    export NIX_CONFIG_DEV_ROOT="$(pwd -P)"
    export NIX_CONFIG_DEV_TOOLS=${pkgs.lib.makeBinPath tools}
    mkdir -p .direnv
    ln -sfn ${pkgs.kitty.src} .direnv/kitty-src
    if [ -f scripts/git-hooks.sh ] && git rev-parse --show-toplevel >/dev/null 2>&1; then
      bash scripts/git-hooks.sh || echo "Git hooks could not be activated. Run just setup to verify." >&2
    fi
  '';
}
