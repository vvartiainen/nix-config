{
  lib,
  pkgs,
  config,
  ...
}:
let
  deltaRenderer = pkgs.callPackage ./lazygit/lazygit-delta.nix { };
  # The generated script only registers itself with compdef, so an autoloaded
  # copy also has to complete the first call.
  zshCompletion = pkgs.runCommand "lazygit-zsh-completion" { } ''
    mkdir -p "$out/share/zsh/site-functions"
    {
      ${lib.getExe config.programs.lazygit.package} completion zsh
      echo '_lazygit "$@"'
    } > "$out/share/zsh/site-functions/_lazygit"
  '';
in
{
  # The configured diff renderer invokes delta, including when imported alone.
  home.packages = [
    pkgs.delta
    zshCompletion
  ];

  programs.lazygit = {
    enable = true;
    # The `lg` wrapper changes the shell to the repository open when
    # LazyGit quits, such as a worktree selected in it.
    enableZshIntegration = true;

    settings = {
      git = {
        diffRenderers = [
          {
            name = "delta";
            command = lib.getExe deltaRenderer;
            colorArg = "always";
          }
        ];
        autoFetch = true;
        parseEmoji = true;
      };

      os = {
        editPreset = "nvim-remote";
      };

      # Updates come through nix
      update.method = "never";
      promptToReturnFromSubprocess = false;

      gui = {
        switchTabsWithPanelJumpKeys = true;
        showDivergenceFromBaseBranch = "arrowAndNumber";
        nerdFontsVersion = "3";
        showNumstatInFilesView = true;
        expandFocusedSidePanel = true;
        shrinkSidePanelsToContent = true;
        showCommandLog = false;
        showRandomTip = false;
        theme = {
          activeBorderColor = [
            "#fab387"
            "bold"
          ];
          inactiveBorderColor = [ "#89b4fa" ];
          optionsTextColor = [ "#89b4fa" ];
          selectedLineBgColor = [ "#313244" ];
          cherryPickedCommitBgColor = [ "#45475a" ];
          cherryPickedCommitFgColor = [ "#fab387" ];
          unstagedChangesColor = [ "#f38ba8" ];
          defaultFgColor = [ "#cdd6f4" ];
          searchingActiveBorderColor = [ "#f9e2af" ];
          authorColors."*" = "#b4befe";
        };
      };

      keybinding = {
        universal = {
          scrollUpMain-alt2 = [
            "<ctrl+u>"
            "<ctrl+b>"
          ];
          scrollDownMain-alt2 = [
            "<ctrl+d>"
            "<ctrl+f>"
          ];
          # ö/ä and Ö/Ä match the nvim [ ] and { } mappings on the Finnish layout
          prevTab = [
            "["
            "ö"
          ];
          nextTab = [
            "]"
            "ä"
          ];
          decreaseContextInDiffView = [
            "{"
            "Ö"
          ];
          increaseContextInDiffView = [
            "}"
            "Ä"
          ];
        };
        # Files panel defaults would shadow the ctrl+f/ctrl+b scrolling above
        files = {
          findBaseCommitForFixup = "<ctrl+x>";
          openStatusFilter = "F";
        };
      };
    };
  };
}
