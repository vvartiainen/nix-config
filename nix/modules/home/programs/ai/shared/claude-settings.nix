# Claude Code settings and files that the Mac's module and the agent VM both
# apply, apart from permissions, sandboxing and auto mode, so the two stay in
# step.
{ lib, pkgs }:
let
  jsonFormat = pkgs.formats.json { };
  defaults = (import ./client-defaults.nix).claude;

  statusLine = pkgs.writeShellApplication {
    name = "claude-statusline";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.jq
    ];
    text = builtins.readFile ../clients/claude/claude-statusline.sh;
  };

  catppuccinMocha = jsonFormat.generate "claude-code-catppuccin-mocha.json" {
    name = "Catppuccin Mocha";
    base = "dark";
    overrides = {
      claude = "#cba6f7";
      claudeShimmer = "#f5c2e7";
      text = "#cdd6f4";
      inverseText = "#1e1e2e";
      inactive = "#7f849c";
      inactiveShimmer = "#9399b2";
      subtle = "#585b70";
      suggestion = "#b4befe";
      permission = "#89b4fa";
      permissionShimmer = "#b4befe";
      remember = "#f9e2af";
      success = "#a6e3a1";
      error = "#f38ba8";
      warning = "#fab387";
      warningShimmer = "#f9e2af";
      merged = "#cba6f7";
      promptBorder = "#6c7086";
      promptBorderShimmer = "#9399b2";
      planMode = "#94e2d5";
      autoAccept = "#f5c2e7";
      bashBorder = "#f38ba8";
      ide = "#74c7ec";
      fastMode = "#f9e2af";
      fastModeShimmer = "#f5e0dc";
      diffAdded = "#394545";
      diffRemoved = "#493446";
      diffAddedDimmed = "#2c323a";
      diffRemovedDimmed = "#33293a";
      diffAddedWord = "#4e6356";
      diffRemovedWord = "#694459";
      userMessageBackground = "#313244";
      userMessageBackgroundHover = "#45475a";
      bashMessageBackgroundColor = "#313244";
      memoryBackgroundColor = "#313244";
      selectionBg = "#45475a";
      rate_limit_fill = "#cba6f7";
      rate_limit_empty = "#45475a";
      briefLabelYou = "#89b4fa";
      briefLabelClaude = "#cba6f7";
      red_FOR_SUBAGENTS_ONLY = "#f38ba8";
      blue_FOR_SUBAGENTS_ONLY = "#89b4fa";
      green_FOR_SUBAGENTS_ONLY = "#a6e3a1";
      yellow_FOR_SUBAGENTS_ONLY = "#f9e2af";
      purple_FOR_SUBAGENTS_ONLY = "#cba6f7";
      orange_FOR_SUBAGENTS_ONLY = "#fab387";
      pink_FOR_SUBAGENTS_ONLY = "#f5c2e7";
      cyan_FOR_SUBAGENTS_ONLY = "#89dceb";
    };
  };

  keybindings = jsonFormat.generate "claude-code-keybindings.json" {
    "$schema" = "https://www.schemastore.org/claude-code-keybindings.json";
    bindings = [
      {
        context = "Chat";
        bindings = {
          "alt+a" = "command:tasks";
          "alt+t" = "command:effort";
          "alt+y" = "command:copy";
        };
      }
      {
        context = "Select";
        bindings = {
          j = "select:next";
          k = "select:previous";
          "g g" = "select:first";
          "shift+g" = "select:last";
        };
      }
      {
        context = "Confirmation";
        bindings = {
          j = "confirm:next";
          k = "confirm:previous";
        };
      }
      {
        context = "Tabs";
        bindings = {
          h = "tabs:previous";
          l = "tabs:next";
        };
      }
      {
        context = "ModelPicker";
        bindings = {
          h = "modelPicker:decreaseEffort";
          l = "modelPicker:increaseEffort";
        };
      }
      {
        context = "EffortSlider";
        bindings = {
          h = "effortSlider:decreaseEffort";
          l = "effortSlider:increaseEffort";
        };
      }
      {
        context = "Footer";
        bindings = {
          h = "footer:previous";
          j = "footer:down";
          k = "footer:up";
          l = "footer:next";
        };
      }
      {
        context = "Attachments";
        bindings = {
          h = "attachments:previous";
          l = "attachments:next";
        };
      }
    ];
  };
in
{
  inherit statusLine catppuccinMocha keybindings;

  settings = defaults // {
    "$schema" = "https://json.schemastore.org/claude-code-settings.json";
    autoMemoryEnabled = false;
    theme = "custom:catppuccin-mocha";
    statusLine = {
      type = "command";
      command = lib.getExe statusLine;
    };
    attribution = {
      commit = "";
      pr = "";
    };
    cleanupPeriodDays = 365;
    # Start EnterWorktree and `claude --worktree` checkouts from local HEAD,
    # like codex-worktree, rather than origin's default branch.
    worktree.baseRef = "head";
    env = defaults.env // {
      # Experimental: Claude writes JavaScript that calls its tools. On the
      # Mac each call still goes through deny/ask rules, PreToolUse hooks and
      # the sandbox. Interactive terminal sessions only; SDK hosts such as T3
      # Code ignore it.
      CLAUDE_CODE_EXPERIMENTAL_CODE_MODE = "1";
    };
    disableClaudeAiConnectors = true;
    syncClaudeAiPlugins = false;
    syncClaudeAiSkills = false;
    skillOverrides = builtins.listToAttrs (
      map
        (name: {
          inherit name;
          value = "user-invocable-only";
        })
        [
          "artifact-capabilities"
          "artifact-diagramming"
          "batch"
          "claude-api"
          "claude-approvals"
          "claude-in-chrome"
          "code-review"
          "dataviz"
          "debug"
          "design"
          "design-sync"
          "doctor"
          "fewer-permission-prompts"
          "init"
          "keybindings-help"
          "loop"
          "plugin-authoring"
          "run"
          "run-skill-generator"
          "schedule"
          "security-review"
          "ship"
          "simplify"
          "slides"
          "steward"
          "update-config"
          "verify"
          "whiteboard"
          "workflow-authoring"
        ]
    );
  };
}
