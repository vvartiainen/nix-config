# Agent permissions

Keep routine edits, tests, and local Git work in the sandbox. Review publishing,
privileged operations, and host control as specific actions.
See [agent permissions](../agents/permissions.md) for commands and exceptions.

## One policy, one adapter per client

The [shared policy](../../nix/modules/home/programs/ai/shared/permissions/default.nix)
sets [command rules](../../nix/modules/home/programs/ai/shared/permissions/command-permissions.nix)
and [filesystem rules](../../nix/modules/home/programs/ai/shared/permissions/filesystem-permissions.nix).
Each client translates them into its own permission settings. Shell, file-tool,
and MCP access have separate boundaries. Skills grant no permissions.

## Projects and worktrees

Shared project and worktree roots support work across repositories. Linked
worktrees keep Git metadata in the main checkout, so some clients need narrower
or separately reviewed Git access. Protect live-linked dotfiles and Git config
where the client supports it. Apps load these files directly, and Git can run
commands named in its config.

## Caches and network

Keep caches writable so builds, tools, and tests work. Put agent tool installs
in a separate directory so writes there cannot replace executables used by host
commands. Give persistent tools such as Agent Hub their own writable state.

Allow ordinary downloads and local development traffic. Protect known secret
paths and keep credentials out of readable files and environment variables.
Bind local development servers to loopback. Use authenticated services or narrow
socket grants for host control.

## Host commands and sockets

The Nix daemon runs builds outside the client sandbox. Review operations that
change store or profile state separately. The macOS system configuration
disables Nix's build sandbox because the generated profile exceeds macOS limits.

A Rex, Kitty, or Incus socket can affect work outside the agent's checkout.
Keep those sockets closed by default, use the read-only Rex wrapper for
inspection, and grant a socket only for sessions that need it. Keep SSH keys and
personal credentials in managed storage, and use the restricted Forgejo token
for sandboxed Git.
