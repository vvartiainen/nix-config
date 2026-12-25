{
  lib,
  config,
  options,
  ...
}:
let
  # Home Manager up to 26.05 lacks fastSyntaxHighlighting.
  highlighting =
    if options.programs.zsh ? fastSyntaxHighlighting then
      "fastSyntaxHighlighting"
    else
      "syntaxHighlighting";
in
{
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    dotDir = config.home.homeDirectory;
    ${highlighting}.enable = true;
    autosuggestion = {
      enable = true;
      # Empty: Atuin sets the strategy at runtime.
      strategy = [ ];
    };
    history = {
      path = "$HOME/.zsh_history";
      size = 100000;
      save = 100000;
    };
    shellAliases = {
      ".." = "cd ..";

      rg = "rg --hyperlink-format=kitty";
      ls = "lsd --hyperlink=auto";
      la = "lsd -la --hyperlink=auto";
      lt = "lsd --tree --hyperlink=auto";

      falias = "alias | fzf";
      fhistory = "history | fzf";
      fbinds = "bindkey | fzf";
      fenv = "env | fzf";

      z = "cd";
      zi = "cdi";
      vimode = "bindkey -v";
      sshc = "vi ~/.ssh/config";
      sshkh = "vi ~/.ssh/known_hosts";
      sudops = "ps -axww -o pid,ppid,tty,command | rg '[s]udo'";
      ginit = "git init && touch .gitignore && touch README.md && git add . && git commit -m 'chore: initial commit'";
    };
    # Agent sessions (NIX_CONFIG_AGENT) pass unmatched globs through, as bash does.
    envExtra = ''
      if [[ -n $NIX_CONFIG_AGENT ]]; then
        setopt no_nomatch
      fi
    '';
    initContent = lib.mkMerge [
      (lib.mkOrder 550 ''
        if [[ -n "$ZSH_PROFILE" ]]; then
          zmodload zsh/zprof
        fi
      '')
      ''

        # Functions, not aliases: kitty session restore evals with no_aliases set.
        if (( $+commands[nvim] )); then
          vi() { nvim "$@" }
          vim() { nvim "$@" }
        fi

        autoload -Uz edit-command-line
        zle -N edit-command-line
        bindkey -M emacs '^X^E' edit-command-line
        bindkey -M viins '^X^E' edit-command-line

        bindkey ' ' magic-space
        bindkey '^ ' autosuggest-accept

        zstyle ':completion:*' matcher-list \
          "" 'm:{a-z}={A-Z}' 'r:|[._-]=* r:|=*'

        if (( $+commands[mise] )); then
          eval "$(mise activate zsh)"
        fi

        if [ -f "$HOME/.zsh_local" ]; then
          source "$HOME/.zsh_local"
        fi

        for tf_cmd in terraform tofu; do
          if ! whence -w "_$tf_cmd" >/dev/null 2>&1 && command -v "$tf_cmd" >/dev/null 2>&1; then
            autoload -Uz bashcompinit
            bashcompinit
            complete -o nospace -C "$(command -v "$tf_cmd")" "$tf_cmd"
          fi
        done
        unset tf_cmd

        _uv_load_completion() {
          local completion
          case $service in
            uv) completion=$(command uv generate-shell-completion zsh 2>/dev/null) ;;
            uvx) completion=$(command uvx --generate-shell-completion zsh 2>/dev/null) ;;
          esac
          if [[ $completion == "#compdef $service"$'\n'* ]]; then
            eval "$completion"
            "_$service" "$@"
          else
            _files
          fi
        }
        compdef _uv_load_completion uv uvx

        if [[ -n "$ZSH_PROFILE" ]]; then
          zprof
        fi
      ''
    ];
  };
}
