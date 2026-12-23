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
  # fzf-tab takes over Tab when sourced. Give Tab back to fzf's own widget and
  # open the picker with Shift+Tab. Load it after fzf's completion (order 910)
  # and before fast-syntax-highlighting, which wraps existing widgets.
  programs.zsh.initContent = lib.mkOrder 950 ''
    if [[ $options[zle] = on ]]; then
      source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
      for keymap in emacs viins; do
        bindkey -M $keymap '^I' fzf-completion
        bindkey -M $keymap '^[[Z' fzf-tab-complete
      done
      unset keymap
      # fzf-tab turns grouping off for all completion. Limit that to the picker.
      zstyle -e ':completion:*' list-grouped \
        '(( IN_FZF_TAB )) && reply=(false) || reply=(true)'
      # Use the colors below in the picker too.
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
  # Home Manager releases up to 26.05 use flat widget option names. There
  # fzf binds Ctrl+R unconditionally; Atuin initializes later and wins.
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
