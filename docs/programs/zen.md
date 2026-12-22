# Zen Browser

Use the **Temporary** space (⏳) for interviews or screen sharing. It shares the
Personal container and its Essentials. Close the regular tabs in Temporary
when you're done to start fresh next time.

| Shortcut               | Action                                                                                  |
| ---------------------- | --------------------------------------------------------------------------------------- |
| Ctrl+Shift+G           | Collapse all folders in the current space. Press again to expand them.                  |
| Ctrl+Shift+P           | Collapse the current space's pinned tabs and folder rows. Press again to show them.     |
| Ctrl+Shift+Cmd+H / L   | Move the active tab or selected tabs to the previous / next Space and follow them.      |
| Cmd+Shift+Option+K / J | Move the active tab up / down within the current Space.                                 |
| Cmd+0                  | Select the first regular tab in the current space, skipping Essentials and pinned tabs. |
| Cmd+9                  | Select the last visible tab.                                                            |
| Cmd+Option+0           | Reset page zoom.                                                                        |

Quit Zen before applying the configuration. The managed profile allows
unsigned add-ons and experimental APIs so it can load the local extension.

The Space move shortcuts use Zen's current Space order and wraparound setting.
They skip Essentials and empty placeholder tabs. The tab reorder shortcuts also
skip Essentials and keep pinned tabs among pinned tabs.

Find **Zen Tab Shortcuts** in `about:addons` and rebind its other keys under
**Manage Extension Shortcuts**. If it is missing, check `about:policies` for
installation errors.

The managed profile clears Little Zen’s global shortcut and sends external links
to the most recent Space by default. Individual Space Routing rules can still
choose a different destination.
