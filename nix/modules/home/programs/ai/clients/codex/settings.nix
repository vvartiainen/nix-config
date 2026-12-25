{
  lib,
  homeDirectory,
}:
{
  web_search = "live";
  features = {
    mentions_v2 = false;
    apps = false;
    memories = false;
  };
  skills = {
    include_instructions = false;
    bundled.enabled = false;
    config =
      map
        (name: {
          path = "${homeDirectory}/.codex/skills/.system/${name}/SKILL.md";
          enabled = false;
        })
        [
          "review-agent"
          "skill-creator"
          "skill-installer"
          "openai-docs"
          "imagegen"
        ];
  };
  plugins =
    lib.genAttrs
      [
        "codex-app-tools@openai-bundled"
        "browser@openai-bundled"
        "unified-computer-use@openai-bundled"
        "computer-use@openai-bundled"
        "visualize@openai-bundled"
        "documents@openai-primary-runtime"
        "pdf@openai-primary-runtime"
        "spreadsheets@openai-primary-runtime"
        "presentations@openai-primary-runtime"
        "template-creator@openai-primary-runtime"
      ]
      (_: {
        enabled = false;
      });

  tui = {
    theme = "catppuccin-mocha";
    resume_cwd = "current";
    animations = false;
    effects.starfield = false;
    presets = {
      "0" = {
        label = "Model";
        input = "/model";
      };
      "1" = {
        label = "Review";
        input = "/review";
      };
      "2" = {
        label = "Subagents";
        input = "/subagents";
      };
    };
    status_line_use_colors = true;
    status_line = [
      "model-with-reasoning"
      "current-dir"
      "git-branch"
      "context-used"
      "five-hour-limit"
      "weekly-limit"
      "estimated-thread-cost"
    ];
    keymap.global = {
      open_transcript = [
        "ctrl-o"
        "ctrl-t"
      ];
      copy = "alt-y";
    };
    keymap.chat = {
      open_presets = "alt-p";
      increase_reasoning_effort = [
        "alt-t"
        "alt-."
        "shift-up"
      ];
      decrease_reasoning_effort = [
        "alt-shift-t"
        "alt-,"
        "shift-down"
      ];
    };
  };
}
