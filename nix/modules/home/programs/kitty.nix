{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.activation.kittySocketDirectory = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.coreutils}/bin/install -d -m 700 ${lib.escapeShellArg "${config.home.homeDirectory}/.local/state/kitty"}
  '';

  programs.zsh.shellAliases.kitty-here = ''/usr/bin/open -na kitty --args --session=none --directory "$PWD"'';

  programs.zsh.initContent = ''
    # Kitty injects integration only into its first shell; load it again after `exec zsh`.
    if [[ $TERM == xterm-kitty && -n $KITTY_INSTALLATION_DIR &&
          -r $KITTY_INSTALLATION_DIR/shell-integration/zsh/kitty-integration ]] &&
       (( ! $+_ksi_state )); then
      export KITTY_SHELL_INTEGRATION=enabled
      autoload -Uz -- "$KITTY_INSTALLATION_DIR"/shell-integration/zsh/kitty-integration
      kitty-integration
      unfunction kitty-integration
    fi

    [[ $TERM == xterm-kitty ]] && alias ssh='kitten ssh'
  '';
}
