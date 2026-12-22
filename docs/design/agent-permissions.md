# Agent permissions

The sandbox limits accidental host changes and access to known credentials.
Assume a determined agent can escape. See [agent permissions](../agents/permissions.md)
for daily use and troubleshooting.

## What the boundary is for

Routine edits, tests and local commits should work without approval.
Review publishing, privileged operations and host control individually.
An earlier, stricter policy cost more prompts than it was worth, so add a
restriction only for a concrete risk.

- [Publishing prompts](../agents/permissions.md#git-and-the-forge) catch common
  commands. Scope tokens and protect branches to enforce limits on the server.
- Shared project access lets clients edit each other's hooks. A later session
  can run those changes on the host. Review [project files](../agents/permissions.md#files)
  before trusting a checkout.
- Internet access lets commands send anything they can read, including shared
  temporary files and caches. Pi and OpenCode commands can read their own
  client's credentials. Load only trusted extensions and MCP servers.
- Nix builds run through the daemon outside the client sandbox. This Mac
  also disables Nix's build sandbox. Review build inputs before running them.

## One policy, one adapter per client

Change [command rules](../../nix/modules/home/programs/ai/permissions/command-permissions.nix)
or [filesystem rules](../../nix/modules/home/programs/ai/permissions/filesystem-permissions.nix)
for shared behavior. Add new credential locations to the filesystem exclusions.
Check [each affected client](../../nix/modules/home/programs/ai/clients/)
separately. A file-tool restriction may leave shell or MCP access open.
Skills grant no permissions.
