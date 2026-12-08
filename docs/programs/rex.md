# Rex

The Rex GUI app runs the server; this flake supplies the CLI and terminfo.
Keybindings are in [keybindings](../keybindings.md#rex).

## Reload

Run `rex config reload` (or `reloadall`) for Lua changes. Quit Rex before
applying GUI preference changes, then reopen it.

## Theme

Select **Apply Catppuccin Mocha** in Rex's palette once per Mac and after
palette changes.

## Remote access

Run `rex terminfo setup` once for the SSH fallback. Each agent host needs its
own Rex server, added separately in the Mac app, iPhone and CLI. Keep pairing
details private, and check access from the phone on cellular.

The Mac app uses the 1Password SSH agent for `ssh://` hosts. Enable the SSH
agent in 1Password before connecting.

## Agents

Agents use `rex-read` for supported queries and `rex-view` for log views.
Reserve the `agent-*` session prefix for those views. See
[agent permissions](../agents/permissions.md#terminal-and-vm-control) for
client-specific socket access.

## Update

Run `just up rex` to check for a new CLI preview. Use the
[macOS preview appcast](https://blob.superlogical.com/public/rex-app/preview/appcast.xml)
to find the latest GUI build and its bundled server version. Update the GUI
pin in `nix/modules/darwin/programs/rex.nix` and keep the CLI in `flake.lock`
on the same preview version as the bundled server.
