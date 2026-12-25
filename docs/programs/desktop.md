# Desktop

yabai, skhd, SketchyBar and JankyBorders run as Nix-managed launchd services;
Vicinae is the launcher. Shortcuts are in [keybindings](../keybindings.md);
permissions and Spaces are in
[new Mac setup](../runbooks/new-mac.md#after-the-first-activation). The
knowledge base describes [layouts, fullscreen and Vicinae](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/desktop.md)
in detail.

## Reload after changes

```sh
reloadall        # yabai rules, skhd bindings, SketchyBar and Rex Lua config
reloadyabai      # after removing or renaming yabai rules or signals
reloadskhd       # restart skhd
reloadsketchybar # after editing linked SketchyBar files
```

JankyBorders restarts during activation when its settings change. The
configuration manages the skhd service.

## Create Spaces

**Ctrl+Alt+Cmd+N** creates a Space. With SIP enabled it uses Mission Control.
Check your Spaces before retrying after a timeout. Diagnose without adding a Space:

```sh
~/.config/yabai/create-space.sh --diagnose
```

SketchyBar shows Spaces 1–10. Remove Spaces in Mission Control when
`yabai -m space --destroy` cannot.

## Layouts

Every Space starts in the stack layout. These change the current Space until
yabai restarts:

| Key            | Layout                                                        |
| -------------- | ------------------------------------------------------------- |
| Ctrl+Alt+Cmd+S | Stack                                                         |
| Ctrl+Alt+Cmd+B | BSP                                                           |
| Ctrl+Alt+Cmd+C | Scroll: a row of full-height columns that share one width     |
| Ctrl+Alt+Cmd+A | Accordion: the focused window, with a strip of each other one |

JankyBorders outlines the focused window in bsp and scroll only. After changing
layout outside the bindings, run `~/.config/yabai/borders-layout.sh`.

## Real fullscreen

To fill the display and keep SketchyBar, use zoom (**Ctrl+Alt+Return** in bsp).
Real fullscreen also covers SketchyBar, but loads a library into the app as
root until the app quits. Load it by hand, then press **Ctrl+Alt+Cmd+Return**
on a bsp Space:

```sh
sudo /opt/yabai/bin/yabai --load-rfs "$(pgrep -xo kitty)"
```

Do not add a passwordless `--load-rfs` sudo rule or set
`amfi_get_out_of_my_way=1`. Both weaken protection beyond this feature.

## Vicinae

**Cmd+Space** opens Vicinae. Managed preferences live in
`nix/modules/darwin/programs/vicinae.nix` and override GUI settings;
extensions and sign-ins stay local. It has custom commands to ask AI, open T3
worktrees and copied paths in Kitty, eject disks, toggle function keys and run
Time Machine. The Time Machine commands need Full Disk Access. The T3 worktree
picker needs the T3 Code CLI at `~/.local/bin/t3`.

Clipboard commands send text only when you submit. Avoid sensitive text.

Restart Vicinae if extension commands are missing or duplicated. For script
changes, use **Reload Script Directories**.

```sh
launchctl kickstart -k gui/$(id -u)/org.nix-community.home.vicinae
```
