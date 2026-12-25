# Desktop, browser and terminal keybindings

In Kitty and Rex, **Alt means Right Option**; Left Option keeps keyboard-layout
characters. Agent prompt controls are in [agent CLI keybindings](agents/keybindings.md).

**Cmd+´** (the Finnish **´** key without Shift) toggles Zen's sidebar and
Kitty's tab bar, also in navigation mode; **Cmd+S** still works.
In T3 Code it toggles the right panel, and **Cmd+S** stashes the draft.

## Global shortcuts

| Key                                                                  | Action                                                                                |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| Left Cmd+Option+Space                                                | Open Spotlight                                                                        |
| Ctrl+Cmd+Z / K / C / O / M / E                                       | Open or focus Zen / Kitty / Calendar / Obsidian / Mail / Finder                       |
| Ctrl+Shift+Space                                                     | Toggle the quick-access terminal                                                      |
| Cmd+Space                                                            | Toggle Vicinae (see [Vicinae](programs/desktop.md#vicinae))                           |
| Ctrl+Cmd+U                                                           | Toggle CodexBar's usage menu                                                          |
| Globe (Fn), hold                                                     | Dictate with Wispr Flow (see [dictation](programs/dictation.md))                      |
| Ctrl+1–9 / Left / Right                                              | Select Space / previous / next Space                                                  |
| Ctrl+Alt+H/J/K/L                                                     | Focus window left/down/up/right                                                       |
| Ctrl+Alt+Return                                                      | Zoom the window within the Space                                                      |
| Ctrl+Alt+Down                                                        | Rotate the Space by 90 degrees                                                        |
| Ctrl+Alt+Cmd+H/J/K/L                                                 | Swap window left/down/up/right                                                        |
| Ctrl+Alt+Cmd+1–6 / Left / Right                                      | Move window to that / previous / next Space and follow it                             |
| Ctrl+Alt+Cmd+Up / Down                                               | Move the Space to the next / previous position                                        |
| Ctrl+Alt+Cmd+N / D                                                   | [Create](programs/desktop.md#create-spaces) / destroy a Space                         |
| Ctrl+Alt+Cmd+S / B                                                   | Stack / BSP layout on this Space                                                      |
| Ctrl+Alt+Cmd+F                                                       | Toggle zoom on every window in the Space                                              |
| Ctrl+Alt+Cmd+R                                                       | Restart yabai                                                                         |
| Ctrl+Alt+Cmd+C                                                       | Scroll layout on this Space ([layouts](programs/desktop.md#layouts))                  |
| Ctrl+Alt+Cmd+A                                                       | Accordion layout on this Space ([layouts](programs/desktop.md#layouts))               |
| Ctrl+Alt+Left / Right                                                | Look along the row in scroll layout                                                   |
| Ctrl+Alt+Cmd+Return                                                  | Toggle [real fullscreen](programs/desktop.md#real-fullscreen) in bsp, for loaded apps |
| Ctrl+Alt+P/N                                                         | Previous / next window, including stacks                                              |
| Cmd+Tab                                                              | Cycle yabai windows                                                                   |
| Cmd+Left Option+H/J/K/L                                              | Resize the focused window; in scroll layout, H/L resizes all columns                  |
| Ctrl+N/P in Vicinae                                                  | Next / previous result                                                                |
| Ctrl+N/P in Slack                                                    | Down / up in menus, search and message editing                                        |
| Ctrl+Shift+J/K in Slack                                              | Next / previous channel or DM                                                         |
| Right Option+1–9 in Kitty (including the quick-access window) or Rex | Jump to tab; other apps and Left Option keep typing characters                        |

Global shortcuts override app shortcuts, so Ctrl+Shift+Space blocks
JetBrains smart completion. Ctrl+Space reaches apps; macOS input-source
shortcuts are disabled.

## Window and resize modes

Press **Right Cmd+Right Option+W** (also Ctrl+Alt+W) for window mode.
Release the modifiers, then use:

| Key in window mode | Action                                                                                                             |
| ------------------ | ------------------------------------------------------------------------------------------------------------------ |
| H / J / K / L      | Focus left / down / up / right                                                                                     |
| Shift+H/J/K/L      | Move the window beside its neighbour                                                                               |
| Cmd+H/J/K/L        | Resize by 100 pixels; add Shift for 25 pixels. In scroll layout, H/L resizes all columns by 5% or 1% of the screen |
| B / Shift+B / S    | Balance / BSP layout / stack layout                                                                                |
| F                  | Zoom within the current Space                                                                                      |
| 1–6                | Move window to that Space and follow it                                                                            |
| R                  | Switch to resize mode                                                                                              |

**Right Cmd+Right Option+R** (also Ctrl+Alt+R) enters resize mode: H/J/K/L
resizes and W returns to window mode. Modes stay active until **Escape,
Return, Ctrl+Alt+W or the Right Cmd+Right Option chord of the current mode**.
SketchyBar shows the mode and key hints. All yabai shortcuts are in
[the bindings](../dotfiles/skhd/yabai).

## App navigation modes

With **Zen, Kitty or Rex** focused (including the Kitty quick-access window),
press **Right Cmd+Right Option+Space**, then release the modifiers.
**Escape, Return or the entry chord** exits the mode.
Right Cmd+Right Option+W/R switches to window/resize mode. Pickers and
typing actions exit the mode; exit it before answering a confirmation or
clicking a text field. SketchyBar must run for automatic exit on app switch.

### Zen

| Key in Zen mode               | Action                                  |
| ----------------------------- | --------------------------------------- |
| H / L                         | Previous / next horizontal workspace    |
| J / K                         | Next / previous vertical tab            |
| N                             | Exit mode and open a new tab            |
| O                             | Exit mode and focus the address bar     |
| F                             | Exit mode and find in the page          |
| Cmd+T / Cmd+L / Cmd+K / Cmd+F | Exit mode and perform the native action |

Outside mode:

| Key                    | Action                                                                         |
| ---------------------- | ------------------------------------------------------------------------------ |
| Ctrl+Shift+G           | Collapse or expand all folders in the current Space                            |
| Ctrl+Shift+P           | Collapse or show the current Space's pinned tabs and folder rows               |
| Ctrl+Shift+J / K       | Next / previous tab                                                            |
| Ctrl+Shift+H / L       | Previous / next Space                                                          |
| Ctrl+Shift+Cmd+H / L   | Move the active or selected tabs to the previous / next Space and follow them  |
| Cmd+Shift+Option+K / J | Move the active tab up / down within the current Space                         |
| Cmd+0                  | Select the first regular tab in the Space, skipping Essentials and pinned tabs |
| Cmd+9                  | Select the last visible tab                                                    |
| Cmd+Option+0           | Reset page zoom                                                                |
| Ctrl+Shift+D           | Add or remove the current site in Dark Reader                                  |

Rebind Ctrl+Shift+G, Ctrl+Shift+P and Cmd+0 under **Manage Extension
Shortcuts** in `about:addons`. The tab move shortcuts are fixed in
[the extension](../dotfiles/zen/tab-shortcuts/api.js).

### Kitty

| Key in Kitty mode    | Action                                                                           |
| -------------------- | -------------------------------------------------------------------------------- |
| H / L or Shift+H / L | Move tab backward / forward                                                      |
| J / K                | Next / previous window in the tab                                                |
| Shift+J / K          | Move window forward / backward                                                   |
| Ctrl+H / J / K / L   | Swap window with its neighbour in that direction                                 |
| Cmd+H / J / K / L    | Make window narrower / shorter / taller / wider; stay in mode                    |
| B                    | Reset window sizes in the tab                                                    |
| 1–9                  | Jump to tab                                                                      |
| O                    | Next layout                                                                      |
| Z                    | Toggle stack layout                                                              |
| N / T                | New window / tab in the current directory                                        |
| Ctrl+N / Ctrl+T      | Close window / tab; Kitty may ask to confirm closing a tab with running programs |
| F                    | Exit mode and open the fuzzy tab switcher                                        |

Outside mode:

| Key                  | Action                                                                                     |
| -------------------- | ------------------------------------------------------------------------------------------ |
| Ctrl+Shift+J / K     | Next / previous tab (in the current session; F7 → F reaches all)                           |
| Ctrl+Shift+L / H     | Move tab down / up                                                                         |
| Cmd+S                | Toggle the tab bar in the current OS window                                                |
| Cmd+Enter            | New window; add Shift to keep the current directory                                        |
| Cmd+Shift+T          | New tab in the current directory                                                           |
| Ctrl+Shift+T / W     | Detach the tab / window to another OS window or tab                                        |
| Cmd+K / Cmd+Shift+K  | Clear the screen and keep / delete the scrollback                                          |
| Ctrl+Shift+P → N     | Pick a path on screen and open it in Neovim                                                |
| Cmd+U / D            | Scroll up / down by one line                                                               |
| Cmd+Shift+U / D      | Scroll up / down by half a page                                                            |
| Cmd+Plus / Minus / 0 | Font size up / down / reset in the current OS window; add Shift for all windows            |
| F7 → F / G           | Switch tabs / CLI Toolbox sessions                                                         |
| F7 → R / S / X       | [Restart Kitty](programs/terminal.md#restore-and-restart-kitty) / save / close the session |
| F7 → T               | [Copy files](programs/terminal.md#remote-files) to or from an SSH window                   |

### Rex

| Key in Rex mode             | Action                                                                        |
| --------------------------- | ----------------------------------------------------------------------------- |
| K / J                       | Previous / next tab                                                           |
| H / L                       | Previous / next pane                                                          |
| Ctrl+H / J / K / L          | Focus pane left / down / up / right                                           |
| Cmd+H / J / K / L           | Resize pane left / down / up / right by 5%; stay in mode                      |
| 1–9                         | Jump to tab                                                                   |
| T                           | New tab                                                                       |
| N or V / Shift+V            | Split right / down                                                            |
| Cmd+Enter / Cmd+Shift+Enter | Split right / down without changing mode (also works outside navigation mode) |
| Z / B                       | Zoom pane / balance splits                                                    |
| Ctrl+N or Ctrl+V / Ctrl+T   | Close pane / tab; stay in mode for repeated closes                            |
| G or F / S                  | Exit mode and open command palette / session picker                           |

Outside navigation mode:

| Key                          | Action                                                 |
| ---------------------------- | ------------------------------------------------------ |
| Ctrl+Shift+K / J             | Previous / next tab                                    |
| Ctrl+Shift+H / L             | Previous / next pane                                   |
| Ctrl+Shift+1–9               | Jump to tab                                            |
| Cmd+1–9                      | Jump to pane, counted in layout order (left/top first) |
| Ctrl+Shift+F or Ctrl+Shift+Z | Toggle pane zoom                                       |
| Cmd+T                        | New tab                                                |
| Cmd+K                        | Send Ctrl+L to clear the screen and keep scrollback    |
| Cmd+Shift+K                  | Clear the pane and its scrollback                      |

Exit the mode before answering Rex's close confirmation. Remote hosts need
the same Lua bindings.

To load changed bindings, see the reload steps for the
[desktop](programs/desktop.md#reload-after-changes),
[terminal](programs/terminal.md#reload-changes) and [Rex](programs/rex.md#reload).
