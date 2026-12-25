# Agent permissions and sandboxes

Use the sandbox for routine repository work. To change what enforces it, read
[agent boundaries](../design/agent-boundaries.md). The knowledge base has
[each client's limits](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-sandboxes.md),
[the reasons for the policy](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-permission-policy.md)
and [help with blocked commands](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-troubleshooting.md).

## Files

- Use projects, worktrees and scratch space. Edit live-linked dotfiles in a
  worktree because apps load the main checkout directly.
- Known credential paths, private host data, shell history and T3 settings
  are blocked. Keep real secrets outside repositories, because Claude, Codex,
  Pi and OpenCode can read a repository's `.env` files.
- Review project hooks, MCP settings and `.git/config` before starting a
  client in a checkout. Agents can edit some of them, and they can run on the
  host.

## Network and commands

- Internet access is open, so keep credentials in protected storage. Bind a
  Mac-only development server to `127.0.0.1`.
- Use the project's pinned shell first. For one-off tools use `nix shell`,
  `uvx`, `npx` or `go run`. Manage persistent tools through Nix.
- Homebrew, host shell setup, SSH and publishing need review.
- Start `codex` and `copilot` from zsh. It grants Codex a linked worktree's Git
  directories and gives Copilot its sandbox and tool rules.
- Start `pi` from the project root. Run host commands such as `ssh` from a
  regular terminal, because Codex, Pi and OpenCode cannot leave their sandbox.

## Git and the forge

Create [agent tokens](../runbooks/forge-token.md) before publishing from
Claude, Codex, Pi or OpenCode. These tokens act as you, and Git uses HTTPS even
for SSH remotes.

- Run remote Git commands, `gh` and `fj` separately. Use
  `git push origin <branch>`.
- Pushes and `gh` and `fj` writes ask first, even in Claude's auto mode.
  Prompts match command text, so a script can publish without asking, as can
  `git -C <dir> push` in Codex. Token permissions and branch protection are the
  real limits.
- For reads, use `gh api -X GET <path>` and Agent Hub's Forgejo tools. Claude,
  Pi and OpenCode run that form without asking.
- With several remotes and no upstream, name the repository, as in
  `fj pr search -r '<forge-host>/<owner>/<repo>'`.
- After a first push, `unable to write upstream branch configuration` means
  the push succeeded but Git could not save the upstream locally.

## Worktrees

Create worktrees through the client before the sandbox starts, so Git can
write protected files. In T3, attach each thread to its own worktree. Remove
protected worktrees from a regular terminal.

| Client       | Entry point                                          |
| ------------ | ---------------------------------------------------- |
| Codex in zsh | `codex --worktree` or `codex exec --worktree`        |
| Claude Code  | `claude --worktree [name]` or the EnterWorktree tool |
| Copilot      | `copilot --worktree[=name]`                          |

## SSH host verification

Run the following from the workstation checkout. Use the port in the Git
remote and verify any new host-key fingerprint with the administrator.

```sh
just known-host git.example.test --port 2222
just check-host
just switch
ssh-keygen -F '[git.example.test]:2222' -f /etc/ssh/ssh_known_hosts
```

Use `--key-file` for a trusted public key, `--fingerprint` to verify a fetched
key and `--apply` to run the switch as well. The command stops on `@revoked`
and `@cert-authority` records.

## Change the policy

Edit the [command rules](../../nix/modules/home/programs/ai/permissions/command-permissions.nix)
or [filesystem rules](../../nix/modules/home/programs/ai/permissions/filesystem-permissions.nix)
for all clients, then check [each affected client](../../nix/modules/home/programs/ai/clients/).
Copilot's allow list is separate, in
[allowed-commands.nix](../../nix/modules/home/programs/ai/clients/github-copilot-cli/allowed-commands.nix).
Add new credential locations to the filesystem exclusions.

Apply, restart T3 and start a fresh session before testing. In Copilot, run
`/reset-allowed-tools` to clear remembered approvals.
