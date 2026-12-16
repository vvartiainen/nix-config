# Home settings that need no macOS, shared by the Mac and the agent VM.
{
  pkgs,
  lib,
  config,
  repoRoot,
  ...
}:
let
  inherit (import ./link-dotfiles.nix { inherit lib config repoRoot; }) link linkTree;
in
{
  home = {
    sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
      LANG = "en_US.UTF-8";
      PYTHONPYCACHEPREFIX = "${config.xdg.cacheHome}/python";
    };

    sessionPath = [
      "$HOME/.local/bin"
    ];

    file = {
      ".bunfig.toml".source = link ".bunfig.toml";
      ".npmrc".source = link ".npmrc";
      # GUI clients can launch pnpm without XDG_CONFIG_HOME.
      "Library/Preferences/pnpm/config.yaml" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        source = link "pnpm/config.yaml";
      };
      ".yarnrc.yml".source = link ".yarnrc.yml";
      ".rgignore".source = link ".rgignore";
      # TPM treats ~/.config/tmux/tmux.conf as an XDG install and then loads
      # plugins from ~/.config/tmux/plugins, not ~/.tmux/plugins.
      ".tmux.conf".source = link "tmux/tmux.conf";
    };

    packages = with pkgs; [
      cmake
      deadnix
      gdu
      lnav
      luajit
      lychee
      nh
      nixfmt
      ruff
      shellcheck
      shfmt
      statix
      stylua
      yamllint
      yq-go
    ];
  };

  # Homebrew coreutils' g-prefixed GNU du is earlier on PATH.
  programs.zsh.shellAliases.gdu = lib.getExe pkgs.gdu;

  xdg = {
    enable = true;
    configFile = lib.mkMerge [
      (linkTree "nvim")
      (linkTree "yazi")
      {
        "pip/pip.conf".source = link "pip/pip.conf";
        "pnpm/config.yaml".source = link "pnpm/config.yaml";
        "starship.toml".source = link "starship.toml";
        "uv/uv.toml".source = link "uv/uv.toml";
      }
    ];
  };
}
