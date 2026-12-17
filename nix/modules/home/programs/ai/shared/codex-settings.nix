# Codex settings that are not permissions, shared by the Mac module and the
# agent VM so the two stay in step.
{
  lib,
  homeDirectory,
}:
{
  web_search = "live";
  features = {
    # Keep @ focused on files; plugins and skills remain available through $.
    mentions_v2 = false;
    apps = false;
    memories = false;
  };
  skills = {
    # Keep $skill-name available without putting the catalog in context.
    include_instructions = false;
    bundled.enabled = false;
    # Record the individual choices shown by /skills. Use paths so a
    # project's skill with the same name is still available.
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

  # Codex only supports built-in status line items (no custom command),
  # so mirror claude-statusline.sh as closely as possible.
  tui = {
    theme = "catppuccin-mocha";
    resume_cwd = "current";
    # `animations` is the master switch for every effect below; the composer
    # starfield is named too so a future default cannot bring it back.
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
