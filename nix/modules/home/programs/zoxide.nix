{ config, lib, ... }:
{
  programs.zoxide = {
    enable = true;
    enableZshIntegration = false;
  };

  # Agent clients source .zshrc without a line editor and need the builtin cd.
  programs.zsh.initContent = lib.mkOrder 851 ''
    if [[ $options[zle] = on ]]; then
      eval "$(${lib.getExe config.programs.zoxide.package} init zsh --cmd cd)"
    fi
  '';
}
