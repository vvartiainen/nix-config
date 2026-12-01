# Zen Browser

Use the **Temporary** space (⏳) for interviews or screen sharing. It shares the
Personal container and its Essentials. Close the regular tabs in Temporary
when you're done to start fresh next time.

| Shortcut | Action |
| --- | --- |
| Ctrl+Shift+G | Collapse all folders in the current space. Press again to expand them. |
| Ctrl+Shift+P | Collapse the current space's pinned tabs and folder rows. Press again to show them. |
| Ctrl+Shift+Cmd+H / L | Move the active tab or selected tabs to the previous / next Space and follow them. |
| Cmd+0 | Select the first regular tab in the current space, skipping Essentials and pinned tabs. |
| Cmd+9 | Select the last visible tab. |
| Cmd+Option+0 | Reset page zoom. |

Quit Zen before applying the configuration and reopen it afterward. The local
Zen Tab Shortcuts extension uses Zen's folder commands, pinned section toggle,
tab list, and Space move action through a WebExtension Experiment. The managed
Zen profile allows unsigned add-ons and experimental APIs for all extensions in
that profile so it can load the local XPI.

The Space move shortcuts use Zen's current Space order and wraparound setting.
They skip Essentials and empty placeholder tabs. The move shortcuts are registered
directly in the browser because they use three modifiers.

Find **Zen Tab Shortcuts** in `about:addons` and rebind its other keys under
**Manage Extension Shortcuts**. If it is missing, check `about:policies` for
installation errors.

Folder, pinned section and first-tab shortcuts also work when switching to a
Space with no selected tab; they use the focused browser window in that case.

The managed profile clears Little Zen’s global shortcut and sends external links
to the most recent Space by default. Individual Space Routing rules can still
choose a different destination. The profile also disables the macOS activation
stand-in that causes SketchyBar to show Zen on every Space.
