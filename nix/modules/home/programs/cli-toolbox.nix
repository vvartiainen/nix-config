{
  pkgs,
  inputs,
  ...
}:
{
  home.packages = [
    inputs.cli-toolbox.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  programs.zsh.shellAliases = {
    ct = "cli-toolbox";
    fssh = "cli-toolbox ssh connect";
    faws = "eval \"$(cli-toolbox aws profile)\"";
    fkittysession = "cli-toolbox kitty select-session";
  };

  programs.zsh.initContent = ''
    _cli_toolbox_tui() {
      zle -I
      # $TTY, not /dev/tty: crossterm cannot poll /dev/tty on macOS.
      cli-toolbox tui <$TTY
      zle reset-prompt
    }
    zle -N _cli_toolbox_tui
    bindkey -M emacs '^G' _cli_toolbox_tui
    bindkey -M viins '^G' _cli_toolbox_tui
  '';
}
