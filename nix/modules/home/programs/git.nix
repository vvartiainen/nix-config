{
  pkgs,
  lib,
  ...
}:
{
  programs.git = {
    enable = true;
    lfs.enable = true;

    ignores = [
      ".DS_Store"
      "._*"
      ".AppleDouble"
      ".LSOverride"
      "Icon\r"
      ".Spotlight-V100"
      ".Trashes"
      # Claude Code local state
      "**/.claude/.cc-writes/"
      "**/.claude/settings.local.json"
      "**/.claude/worktrees"
      # Older agent-managed worktree directories.
      ".agent-worktrees/"
    ];

    settings = {
      user = {
        name = "Ville Vartiainen";
        email = "12277119+vvartiainen@users.noreply.github.com";
      };

      init.defaultBranch = "main";
      color.ui = "auto";

      core = {
        editor = "nvim";
        pager = "delta";
      };

      interactive.diffFilter = "delta --color-only";
      delta.navigate = true;

      diff = {
        algorithm = "histogram";
        tool = "nvimdiff";
      };
      # nvim.difftool also handles `git difftool --dir-diff` (lazygit ctrl+t on commits)
      difftool.nvimdiff.cmd = ''nvim -c "packadd nvim.difftool" -d "$LOCAL" "$REMOTE"'';

      merge = {
        conflictStyle = "zdiff3";
        tool = "nvimdiff";
      };
      mergetool.nvimdiff = {
        cmd = ''nvim -d "$LOCAL" "$BASE" "$REMOTE" "$MERGED"'';
        trustExitCode = true;
      };

      push.autoSetupRemote = true;
      pull.rebase = true;
      rebase.autoStash = true;
    }
    # Linux hosts (the agent VM) have no keychain.
    // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
      credential.helper = "osxkeychain";
    };
  };
}
