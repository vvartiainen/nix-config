{
  lib,
  options,
  pkgs,
  ...
}:
let
  clipboard = if pkgs.stdenv.hostPlatform.isDarwin then "pbcopy" else "wl-copy";
in
{
  # Order 950: after fzf's completion (910), before fast-syntax-highlighting wraps widgets.
  programs.zsh.initContent = lib.mkOrder 950 ''
    if [[ $options[zle] = on ]]; then
      source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
      for keymap in emacs viins; do
        bindkey -M $keymap '^I' fzf-completion
        bindkey -M $keymap '^[[Z' fzf-tab-complete
      done
      unset keymap
      zstyle -e ':completion:*' list-grouped \
        '(( IN_FZF_TAB )) && reply=(false) || reply=(true)'
      zstyle ':fzf-tab:*' use-fzf-default-opts yes
    fi
  '';

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    defaultCommand = "fd --type f";
    defaultOptions = [
      "--height 80%"
      "--bind 'ctrl-y:execute-silent(${clipboard} <<< {})+abort'"
    ];
    colors = {
      "bg+" = "#313244";
      bg = "#1e1e2e";
      spinner = "#f5e0dc";
      hl = "#f38ba8";
      fg = "#cdd6f4";
      header = "#f38ba8";
      info = "#cba6f7";
      pointer = "#f5e0dc";
      marker = "#f5e0dc";
      "fg+" = "#cdd6f4";
      prompt = "#cba6f7";
      "hl+" = "#f38ba8";
    };
  }
  # Home Manager up to 26.05 uses flat widget option names.
  // (
    if options.programs.fzf ? fileWidget then
      {
        historyWidget.command = "";
        fileWidget.command = "fd --type f";
      }
    else
      { fileWidgetCommand = "fd --type f"; }
  );
}
