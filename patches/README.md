# Local patches

## [skhd-default-mode.patch](skhd-default-mode.patch)

Runs the configured default-mode command when skhd starts or reloads. Our
[default mode](../dotfiles/skhd/yabai) clears the cached mode and refreshes the
SketchyBar keyboard-mode indicator.

Keep this in the [skhd package](../nix/modules/darwin/programs/skhd/skhd-package.nix)
until the selected release runs the command in both paths. The pinned
[v0.2.4](https://github.com/jackielii/skhd.zig/blob/v0.2.4/src/skhd.zig) still
sets the default mode without running its command.

## [yabai-disable-real-fullscreen.patch](yabai-disable-real-fullscreen.patch)

Removes the fork's real fullscreen feature from the scripting addition.
`sudo yabai --load-sa` no longer installs `rfs.dylib`, and `--load-rfs` exits
without loading anything into an app. Real fullscreen injects that library
into other apps as root, and our setup doesn't use it.

Keep this in the [yabai module](../nix/modules/darwin/programs/yabai.nix)
while the pinned source ships real fullscreen. The fork maintainer is
discussing whether to keep it in yabai or move it out in
[Christian-SC26/yabai#23](https://github.com/Christian-SC26/yabai/issues/23).

## [sbarlua-callbacks.patch](sbarlua-callbacks.patch)

Releases one-shot callback references and pops callback errors from Lua's stack.
The patch also reports command failures to waiting callbacks so polling widgets
can finish failed requests.

Keep this in the [SketchyBar module](../nix/modules/darwin/programs/sketchybar.nix)
until its SbarLua package includes equivalent cleanup and failure handling. The
[pinned SbarLua source](https://github.com/FelixKratz/SbarLua/blob/dba9cc421b868c918d5c23c408544a28aadf2f2f/src/sketchybar.c)
retains callback references, and [upstream PR #67](https://github.com/FelixKratz/SbarLua/pull/67)
covers the cleanup with different behavior on command timeouts and pipe failures.
