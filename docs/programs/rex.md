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

Agents run read-only Rex commands through `rex-read`, which takes the same
arguments as `rex`, and open log views through `rex-view`. Both run without a
permission prompt in Claude, Codex and Pi (`pi-rex` in Pi). `rex-view` treats
sessions labelled
`agent-*` as its own; don't use that prefix for your own sessions.
See [agent permissions](../agents/permissions.md#terminal-and-vm-control).

## Update

Run `just up rex` to check for a new CLI preview. Use the
[macOS preview appcast](https://blob.superlogical.com/public/rex-app/preview/appcast.xml)
to find the latest GUI build and its bundled server version. Update the GUI
pin in `nix/modules/darwin/programs/rex.nix` and keep the CLI in `flake.lock`
on the same preview version as the bundled server. Several GUI builds can
share a single CLI preview.
