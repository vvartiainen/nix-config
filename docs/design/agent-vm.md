# Agent VM design

Agents run in a Linux VM on the Mac without permission prompts, so the VM is
the boundary instead of a sandbox around each command. Setup and daily use are
in [the agent VM page](../agents/agent-vm.md); the Mac sandboxes keep their
policy in [agent permissions](agent-permissions.md).

## Lima, not Colima

The VM comes from Lima with Apple Virtualization (`vz`) directly. Colima forces
a network mode in which Lima's `hostLoopback: false` is not supported, and Lima
alone needs no extra dependency.

## Three network layers

Each is enforced on the Mac, outside the guest:

1. `networkOpts.hostLoopback = false` removes the route from the guest to the
   Mac's loopback.
2. A pf rule in the anchor `com.apple/agent-vm` blocks new connections from the
   service account to private, link-local, CGNAT and tailnet, and multicast
   ranges, over TCP and UDP. It works because Lima's user-mode network sends
   guest traffic as ordinary sockets of the process that owns the VM. macOS
   already evaluates `com.apple/*` anchors, so the main ruleset is untouched.
3. Port forwards are off, so the guest cannot bind ports on the Mac.

## Known limits

- The fence covers TCP and UDP, not ICMP.
- The rules belong to the daemon, not to the system pf configuration. A reboot
  clears them, and only the daemon's next run restores them.
- Another tool that flushes pf anchors loses the fence until the daemon
  restarts. `just agent-vm-check` detects it.
- DNS goes through the Mac's resolver, so the guest resolves private names but
  cannot connect to them.

## Tailnet node

The iPhone's T3 Code and Rex apps need an address to connect to, and the
guest has none. The guest runs its own `tailscaled` as a tagged node instead.

- **It fits under the fence.** Tailscale wraps tailnet traffic in connections
  to public addresses (the control server, DERP relays, peers' public
  endpoints), which pf allows. Peers' private endpoints are refused, so those
  connections fall back to a relay or a public path.
- **The tailnet policy keeps it from reaching anything.** `tag:agent-vm` has
  no owner and nothing grants from it, so the node reaches no tailnet device;
  members reach only 443 and 7297. The policy and its tests live in the
  homelab repository, next to `tag:agentbox`, which follows the same pattern.
  This boundary is the tailnet policy, not the Mac: a policy mistake would
  open the tailnet to the guest even with pf intact.
- **Off until enrolled.** `agentVm.tailnet.enable` turns on the T3 service
  and Rex's tailnet listener. Rex exits at start when that listener cannot
  reach `tailscaled`, so turning it on before enrolment would also take down
  Rex over SSH.
- **One node, not one per app.** Rex could run its own embedded node, but
  sharing `tailscaled` with T3's Serve gives the phone one name and one
  enrolment.
- **T3's own runtime, not a Nix package.** The desktop app installs the exact
  runtime it needs in `~/.t3` and adopts a running server without replacing
  it. A Nix build would trail the app (nixpkgs has 0.1.8, the app 0.1.16) and
  need hashes on every update. The cost is a manual restart after an app
  update.
- Turned down: T3 Connect, which works over the guest's internet access but
  covers only T3 and relays through a third party; forwarding the guest's
  ports through the Mac to the tailnet, which would make the Mac part of the
  path.

## Service account

`_agentvm` (uid 348, hidden) owns the VM state in `/var/lib/agent-vm` and
cannot read the owner's home. Guest traffic leaves as its sockets, which is
what the pf rule matches.

## No mounts

Repositories, the Nix store and Docker data live on the guest disk: near-native
I/O, and nothing of the Mac is exposed. The VM is disposable, so a problem is
answered with destroy and recreate. Its configuration is declarative: the Lima
YAML from Nix, a provision script, and Home Manager.

## Ubuntu, not NixOS

The guest is Ubuntu with Nix from apt and a standalone Home Manager. That
reuses the repository's Home Manager modules, with
[base.nix](../../nix/modules/home/base.nix) as the portable part, and needs no
NixOS module set. The configuration is evaluated on the Mac, copied over SSH
and built in the guest, so the guest needs no checkout of this repository.

## Credentials

The Mac opens a reverse SSH tunnel, because the guest has no route to it, and
the credential proxy listens on the Mac's loopback only. The guest holds a
client token and placeholder values. The proxy adds the real tokens and logs
each request.

## SSH

A dedicated client key at `~/.ssh/agent-vm` and no agent forwarding, so the
guest never holds the owner's keys. The host block is system-wide in
`/etc/ssh/ssh_config.d`, and the daemon creates the key when it is missing.

## Agent tooling shared with the Mac

The guest's clients get the Mac's instructions, model and effort defaults,
MCP servers, pipeline-status hook, `dev-workflow`, `workstation` and
`agent-hub` skills, themes and keybindings from the same modules, with
prompts off instead of the Mac's sandboxes. The guest also registers the
hosted Agent Hub as an MCP server and runs `agentctl` in hosted mode: the
Mac's proxy injects the `agent-vm` client token on `/mcp` and `/mcp/*`, so the
guest holds only placeholders. Claude Code, Codex, Pi, OpenCode and
Antigravity report sessions, activity and commands through the shared client
definitions; Pi and OpenCode call the guest's `agentctl` directly instead of
using the Mac's launchd hook sockets. These stay on the Mac:

- Agent Hub's Keychain headers helper, launchd hook sockets and local stdio
  bridge.
- Configuration validation, the global cleanup, betterleaks and agent-audit:
  they guard the Mac's long-lived client state and sandbox policy. The guest
  has neither; it is rebuilt instead.
- Copilot CLI.
