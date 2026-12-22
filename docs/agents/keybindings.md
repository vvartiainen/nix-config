# Agent CLI keybindings

Bindings for Claude Code, Codex, Pi and Copilot CLI. In Kitty and Rex,
**Alt means Right Option**. Left Option types keyboard-layout characters.
See [general keybindings](../keybindings.md) for desktop and terminal controls.

## Prompt and output

| Action                   | Binding     | Coverage and exceptions                                                                                |
| ------------------------ | ----------- | ------------------------------------------------------------------------------------------------------ |
| Send prompt              | Enter       | All four CLIs                                                                                          |
| Insert newline           | Shift+Enter | All four. Codex, Claude and Pi also accept Ctrl+J                                                      |
| Interrupt a running turn | Esc         | Codex, Claude and Pi. Copilot uses Esc twice                                                           |
| Edit prompt externally   | Ctrl+G      | All four CLIs                                                                                          |
| Inspect output           | Ctrl+O      | Codex/Claude open the transcript, Pi expands tools, Copilot expands recent output with an empty prompt |
| Copy last response       | Alt+Y       | Codex and Claude; Claude runs `/copy`                                                                  |

Other controls follow each CLI's defaults.

## Model and reasoning effort

| CLI         | Model                                                         | Effort                                                                           |
| ----------- | ------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| Codex       | Alt+P → 0 recalls the `/model` preset                         | Alt+T raises effort; Alt+Shift+T lowers it                                       |
| Claude Code | Alt+P opens the model picker                                  | Alt+T opens `/effort`; Left/Right adjusts the level, Enter confirms, Esc cancels |
| Pi          | Alt+P opens the model picker; Ctrl+L remains available        | Alt+T cycles thinking effort                                                     |
| Copilot CLI | Ctrl+X → / opens draft-preserving command entry; run `/model` | Use the same model/effort picker                                                 |

Codex Alt+P presets: 0 `/model`, 1 `/review`, 2 `/subagents`.

## Claude navigation

| Context                        | Navigation                                 |
| ------------------------------ | ------------------------------------------ |
| Lists and pickers              | J/K next/previous, G G first, Shift+G last |
| Confirmation options           | J/K next/previous                          |
| Tabs and attachments           | H/L previous/next                          |
| Model picker and effort slider | H/L decrease/increase effort               |
| Footer                         | H/J/K/L left/down/up/right                 |

Letters type normally in text fields, and autocomplete keeps arrow keys.

## Subagents

Claude lists subagents in a panel below the prompt; Codex runs each subagent
in its own thread.

| Action                  | Claude Code                                             | Codex                                                |
| ----------------------- | ------------------------------------------------------- | ---------------------------------------------------- |
| Open subagent list      | Alt+A runs `/tasks`                                     | Alt+P → 2 runs `/subagents`                          |
| Move between agents     | Up/Down or J/K in the panel below the prompt            | Alt+Left / Alt+Right with an empty prompt            |
| Open selected agent     | Enter opens its transcript; messages go to that agent   | Select it in the picker                              |
| Return to the prompt    | Esc                                                     | Alt+Left/Right or the picker back to the main thread |
| Background running work | Ctrl+B or Ctrl+X Ctrl+B                                 | Subagents always run in the background               |
| Stop                    | X stops the selected row; Ctrl+X Ctrl+K twice stops all | Ask the main agent                                   |
| Side chat               | `/btw`                                                  | Ctrl+/ switches between `/side` and its parent       |

In Codex approval prompts from another thread, O opens that thread.

## T3 Code

In this repository, import the scripts from `t3.json` in the project scripts
menu. **Set up worktree** then runs in each new worktree. Run **Open in Kitty**
from a local thread to open its working directory.
In any local project, press Cmd+J and run `kitty-here` in Zsh to open the
terminal’s current directory in a new Kitty window.

These shortcuts work while the T3 terminal and preview are unfocused.

| Action                                    | Binding                   |
| ----------------------------------------- | ------------------------- |
| Next / previous thread                    | Ctrl+Shift+J / K          |
| Model picker                              | Option+P                  |
| Increase / decrease effort                | Option+T / Option+Shift+T |
| Stop current turn                         | Ctrl+Shift+X              |
| Next / previous prompt in the thread      | Ctrl+Shift+N / P          |
| Back / forward through visited pages      | Ctrl+Shift+H / L          |
| Cite the selected reply text              | Option+C                  |
| Run the imported **Open in Kitty** action | Option+K                  |

Cmd+´ toggles the right panel, also from the terminal; skhd sends T3's default
Cmd+Option+B.

Both Option keys work in T3. Other actions keep T3's defaults, such as
Cmd+K for the command palette, Cmd+J for the terminal and Cmd+D for the diff.
If typing a question choice's number goes to the composer, Tab to the choice
and press Space.

## Reload changes

Restart Codex after changing settings. Claude reloads keybindings automatically;
Pi uses `/reload`.
