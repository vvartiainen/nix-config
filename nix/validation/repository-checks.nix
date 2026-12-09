{
  pkgs,
  # Set for the installed copy, whose agent hooks then skip other repositories.
  repoRoot ? null,
}:
let
  tools = with pkgs; [
    bash
    betterleaks
    deadnix
    git
    luajit
    lychee
    nixfmt
    nodejs
    python3
    ruff
    shellcheck
    shfmt
    statix
    stylua
    yamllint
    zsh
  ];
in
pkgs.writeShellApplication {
  name = "nix-config-check";
  runtimeInputs = tools;
  derivationArgs.passthru = { inherit tools; };
  text = ''
    exec python3 ${./check-repository.py} ${
      pkgs.lib.optionalString (repoRoot != null) "--repository ${pkgs.lib.escapeShellArg repoRoot}"
    } "$@"
  '';
}
