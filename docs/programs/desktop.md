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

## Window borders

JankyBorders outlines the focused window in bsp layout only. After changing
layout outside the bindings, run `~/.config/yabai/borders-layout.sh`. Colours
and width are in `nix/modules/home/programs/darwin/jankyborders.nix`. Restart it:

```sh
launchctl kickstart -k gui/$(id -u)/org.nix-community.home.jankyborders
```

## Vicinae

**Cmd+Space** opens Vicinae. Managed preferences live in
`nix/modules/darwin/programs/vicinae.nix` and override GUI settings;
extensions and sign-ins stay local. Managed commands:

- **Ask AI** shows the answer in Vicinae. Type a question and press Return
  for Pi (configured for DeepSeek Flash), or press Tab and enter `claude`
  or `codex` before Return. Each question starts a fresh session using the
  selected CLI’s existing login. Sign in from the terminal first.
- **Summarize Clipboard** sends the copied text to DeepSeek by default.
  Enter `claude` or `codex` to switch providers. The summary appears in
  Vicinae and leaves the clipboard unchanged. Avoid sending sensitive text.
- **Open T3 Worktree in Kitty** lists local directories under `~/.t3/worktrees`
  by project and branch. Choose one to open a new Kitty window. This works
  across projects without importing a T3 script or copying a path.
- **Open Clipboard Directory in Kitty** opens a new window at the copied
  path. Copy the plain path starting with `/` or `~/`, without shell quotes.
- **Eject All Disks**: asks Finder to eject non-busy disks; check Finder
  before unplugging.
- **Toggle Function Keys**: flips standard F1–F12 keys; applying restores the
  declared setting.
- **Start Time Machine Backup** and **Time Machine Backup Status**
  (`Running = 0` means idle); they need Full Disk Access for Vicinae.

Use **Reload Script Directories** if a command is missing. Restart Vicinae:

```sh
launchctl kickstart -k gui/$(id -u)/org.nix-community.home.vicinae
```
