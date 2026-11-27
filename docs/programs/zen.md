# Zen Browser

| Shortcut | Action |
| --- | --- |
| Ctrl+Shift+G | Collapse all folders in the current space. Press again to expand them. |
| Ctrl+Shift+P | Collapse the current space's pinned tabs and folder rows. Press again to show them. |
| Cmd+0 | Select the first regular tab in the current space, skipping Essentials and pinned tabs. |
| Cmd+9 | Select the last visible tab. |
| Cmd+Option+0 | Reset page zoom. |

Quit Zen before applying the configuration and reopen it afterward. The local
Zen Tab Shortcuts extension uses Zen's folder commands, pinned section toggle,
and tab list through a WebExtension Experiment. The managed Zen profile allows
unsigned add-ons and experimental APIs for all extensions in that profile so it
can load the local XPI.

Find **Zen Tab Shortcuts** in `about:addons` and rebind its keys under
**Manage Extension Shortcuts**. If it is missing, check `about:policies` for
installation errors.
