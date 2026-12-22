# Desktop

yabai, skhd, SketchyBar and JankyBorders run as Nix-managed launchd services;
Vicinae is the launcher. Shortcuts are in [keybindings](../keybindings.md);
permissions and Spaces are in
[new Mac setup](../runbooks/new-mac.md#after-the-first-activation). For
closed-lid sessions, see [Amphetamine](amphetamine.md).

## Reload after changes

```sh
reloadall        # yabai rules, skhd bindings, SketchyBar and Rex Lua config
reloadyabai      # after removing or renaming yabai rules or signals
reloadskhd       # restart skhd
reloadsketchybar # after editing linked SketchyBar files
```

JankyBorders restarts during activation. The configuration manages the skhd
service.

## Create Spaces

The create-Space shortcut can use Mission Control with SIP enabled. Check
your Spaces before retrying after a timeout. Diagnose without adding a Space:

```sh
~/.config/yabai/create-space.sh --diagnose
```

SketchyBar shows Spaces 1–10. Remove Spaces in Mission Control when
`yabai -m space --destroy` cannot.

## Try the scroll layout

Every Space starts in the stack layout. To try scrolling on the current Space
only, press **Ctrl+Alt+Cmd+C**. **Ctrl+Alt+Left / Right** looks along the row
without changing focus. **Ctrl+Alt+Cmd+S** returns to stack and
**Ctrl+Alt+Cmd+B** to bsp. Restarting yabai also resets the layout.

Focus, swap and move-to-Space bindings also apply. Warp and zoom do not. All
columns share one width, so **Cmd+Left Option+H / L** and the H / L resize
keys in window and resize modes change every column at once, on all scroll
Spaces. Columns are always full height. To keep a width after yabai restarts,
set it in `yabairc`:

```sh
yabai -m config scroll_column_width 0.66  # 0.5 by default
```

Windows slide only with the scripting addition loaded. Skip the fork's
`try-layouts.sh`: it edits the linked `skhdrc` and takes over Ctrl+Alt+W.

## Try the accordion layout

**Ctrl+Alt+Cmd+A** expands the focused window on the current Space and leaves
a strip of each other window visible above and below it. Focus windows with
**Ctrl+Alt+J / K** or **Ctrl+Alt+P / N**; return to stack or bsp as in scroll.
Resize, warp and zoom do not apply. Change the strip height, in points:

```sh
yabai -m config accordion_ribbon_width 32  # 24 by default
```

## Try real fullscreen

Real fullscreen covers the whole display, including the SketchyBar area and
padding, without a new Space. It loads a library into the app as root, and the
library stays there until the app quits. Load it by hand for each app:

```sh
yabai --check-rfs kitty
sudo /opt/yabai/bin/yabai --load-rfs "$(pgrep -xo kitty)"
```

Then focus the app on a bsp Space and press **Ctrl+Alt+Cmd+Return** to enter
or leave. While the library is loaded, the app's green button and Ctrl+Cmd+F
also use real fullscreen; avoid them in stack and scroll, where yabai keeps
moving the window back.

Do not add the passwordless `--load-rfs` rule the fork documents, or set
`amfi_get_out_of_my_way=1` for apps that refuse the library, such as Safari
and Slack. Both weaken protection beyond this feature.

To keep SketchyBar visible, use zoom instead (**Ctrl+Alt+Return** in bsp).

## Window borders

JankyBorders outlines the focused window in bsp and scroll layouts only. After changing
layout outside the bindings, run `~/.config/yabai/borders-layout.sh`. Colours
and width are in `nix/modules/home/programs/darwin/jankyborders.nix`. Restart it:

```sh
launchctl kickstart -k gui/$(id -u)/org.nix-community.home.jankyborders
```

## Vicinae

**Cmd+Space** opens Vicinae. Managed preferences live in
`nix/modules/darwin/programs/vicinae.nix` and override GUI settings;
extensions and sign-ins stay local. Managed commands:

- **Ask AI**, **Ask About Clipboard** and **Summarize Clipboard** start
  with DeepSeek. Sign in through the terminal first. Each command remembers
  your **Model** selection. **CLI default** follows the selected provider's
  settings. Clipboard commands send text only when you submit. Avoid
  sensitive text.
  Answers stream as they arrive. Codex shows the answer when complete.
  Use **Ask Follow-up** to continue or **Copy Answer** to copy the latest
  reply. Close the answer view to cancel.

- **Open T3 Worktree in Kitty** searches unsettled T3 Code threads by
  title, project or branch. Use the project dropdown to narrow the list.
  Press Return to open a new Kitty window or choose **Copy Worktree Path**
  or **Refresh Threads** from the action menu. Completed turns stay visible
  until settled. The picker needs T3 Code running and its CLI installed at
  `~/.local/bin/t3`. It only lists local checkouts in `~/.t3/worktrees`
  and skips archived threads and subagents.
- **Open Clipboard Directory in Kitty** opens a new window at the copied
  path. Copy the plain path starting with `/` or `~/`, without shell quotes.
- **Eject All Disks**: asks Finder to eject non-busy disks; check Finder
  before unplugging.
- **Toggle Function Keys**: flips standard F1–F12 keys; applying restores the
  declared setting.
- **Start Time Machine Backup** and **Time Machine Backup Status**
  (`Running = 0` means idle); they need Full Disk Access for Vicinae.

Restart Vicinae if extension commands are missing or duplicated.
For script changes, use **Reload Script
Directories**. To restart Vicinae, run

```sh
launchctl kickstart -k gui/$(id -u)/org.nix-community.home.vicinae
```
