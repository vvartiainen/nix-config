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

- **Ask AI**, **Ask About Clipboard** and **Summarize Clipboard** use the
  native Local AI Commands extension. Ask AI takes a question, Ask About
  Clipboard applies your question (explain an error, review code,
  translate) to the copied text, and Summarize Clipboard condenses it.
  Open **Model** to search by provider or model name. Each command
  remembers its selection. The initial choice uses Pi's DeepSeek default.
  Choose **CLI default** under Claude or Codex to follow that client's
  settings. Sign in through the terminal first. Explicit model availability
  depends on your account. Answers stream into the Markdown view as they
  arrive; Codex shows its answer only when it finishes because `codex exec`
  has no token stream. **Ask Follow-up** continues the conversation without
  leaving Vicinae, and **Copy Answer** copies the latest answer. Pop the
  answer view to cancel a request in flight. Both clipboard commands send
  clipboard text only on submission. Avoid sensitive text.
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
