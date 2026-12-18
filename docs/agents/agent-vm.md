# Agent VM

Coding agents run without permission prompts inside a Linux VM. The Mac
blocks direct access to its network and tailnet. A [credential proxy](#credentials)
handles service logins. See the [VM design](../design/agent-vm.md) for the
network limits and [agent permissions](permissions.md) for Mac sandboxes. A
Windows PC runs the same guest [in WSL 2](agent-vm-wsl.md).

## Setup

The Mac needs read access to the `agent-hub`, `agent-secret-proxy` and
`agent-skills` repositories on Forgejo over SSH. Opt in, then switch:

```nix
# ~/.config/nix-config-host/default.nix
agentVm = true;
```

```sh
just switch
just agent-vm-setup
```

`just agent-vm-setup` waits for first boot, then runs `agent-vm-apply`,
`agent-vm-proxy`, `agent-vm-check`, `agent-vm-t3-restart` and
`agent-vm-rex-restart` in turn. To start over with an empty
disk, run `just agent-vm-recreate`. Both take the proxy service list as an
argument and default to `AGENT_VM_SERVICES` from your environment, or
`claude-code,codex,deepseek,forgejo,opencode-go,agent-hub` without it.

A recreated VM keeps its identity. `agent-vm-destroy`, `agent-vm-setup` and
`agent-vm-tailnet-enrol` save the guest's SSH host keys, Tailscale state and
T3 Code environment ID to `~/.ssh/agent-vm-identity.tar`, and setup restores
them into a new guest. Rex and other SSH clients then see the same host key,
T3 Code sees the same machine, and the tailnet node comes back without a new
enrolment. Threads and device pairings live on the guest disk and are not
kept. Delete the archive to let
the next VM start with a new identity.

The switch starts `org.nixos.agent-vm`. On first boot it downloads Ubuntu
and provisions the guest. Follow progress in `/var/log/agent-vm.log`.

`just agent-vm-apply` evaluates the configuration on the Mac and builds it
in the guest. Allow 3 to 10 minutes and about 9 GB for the first build.

**Each `just agent-vm-proxy` call replaces the service list.** The default
is the list above. Include every service you want to keep. Pi and
OpenCode use `opencode-go`, Forgejo uses `forgejo`, GitHub uses `github`
and Agent Hub uses `agent-hub`.

Store each secret on the Mac with `agent-proxy setup --services NAME`.
For Antigravity, create a Gemini API key in Google AI Studio and run
the following on the Mac.

```sh
agent-proxy setup --services gemini
just agent-vm-proxy claude-code,codex,opencode-go,forgejo,gemini,agent-hub
```

The Agent Hub service uses the client `agent-vm`. Store its token with
`agent-proxy secret set agent-hub`, then include `agent-hub` in the service
list.

Run `just agent-vm-proxy-ui` on the Mac and open the full URL printed in the
terminal, including `#token=…`. The UI connects to the Mac's running proxy.
Look for `agent-vm` in **Clients** or inspect its traffic in **Requests**.
The recipe runs the UI from the active proxy's revision. Its first launch for
a source revision or Node.js version installs the locked npm dependencies in
`~/Library/Caches/nix-config/agent-vm-proxy-ui` (or under `XDG_CACHE_HOME`).

`just agent-vm-check` serves a throwaway page on every interface of the Mac and
checks from the guest that the Mac, its local network and the tailnet are
unreachable and that the public internet is reachable.

## Daily use

`ssh agent-vm` opens a shell. Clone repositories inside the guest, under
`/home/agent`, over HTTPS; nothing is mounted from the Mac. Docker and Compose
work.

The `agent-vm` block in `/etc/ssh/ssh_config.d` holds the port and the key, so
any SSH client on the Mac can use the name.

For T3 Code, add an SSH environment and type `agent-vm` as the host, leaving
the user and port empty. T3 suggests only hosts from `~/.ssh/config`, so the
name is not in its list. The environment appears as `lima-agent`, the guest's
hostname. The phone reaches the VM over the [tailnet](#tailnet) instead; do
not use "Link a machine" or T3 Connect for it.

Guest ports are not forwarded to the Mac. To open a guest service in a Mac
browser, forward it: `ssh -L 8080:127.0.0.1:8080 agent-vm`.

## Clients

The guest uses the Mac's [client defaults](config.md) with prompts and
client sandboxes off. The proxy supplies credentials.

- Claude Code starts with `bypassPermissions` and shares the Mac's theme,
  status line, keybindings, skill overrides, worktree base, transcript cleanup,
  auto-memory and code mode.
- Codex shares web search, features, plugins, TUI and skill settings.
- Pi shares its packages and model defaults. OpenCode follows Pi's model.
- T3 Code in the guest lists Pi and OpenCode as providers next to Claude and
  Codex.
- Nothing below the home directory asks for trust. Claude Code and Pi trust
  every workspace, `codex` runs hooks without review, direnv loads any
  `.envrc` and mise loads any project config.

## Rex

Home Manager installs Rex and its terminfo from the pinned preview and starts
the personal server as a systemd user service. Provisioning enables lingering,
so the service runs at boot and between logins. Add `ssh://agent-vm` in the Rex
Mac app to connect through the VM's existing SSH entry.

To move an existing manual `--user` installation to Home Manager, save your
work in Rex first. Stopping the manual service ends its running terminal
processes. Inside the VM, remove the manual systemd units and move the old
binary off the `rex` command path:

```sh
~/.local/bin/rex server uninstall
mv ~/.local/bin/rex ~/.local/bin/rex.before-nix
```

Then run `just agent-vm-apply` from the Mac. In a fresh VM shell, use
`rex --autostart=false server status` to verify the service. Rex uses the same
per-user state directory after the switch.

## Tailnet

The VM is its own tailnet node, `agent-vm`, tagged `tag:agent-vm`, so the T3
Code and Rex apps on the iPhone reach it. The homelab tailnet policy lets your
devices reach TCP 443 (T3 Code through Tailscale Serve) and 7297 (Rex) on it,
and lets the node reach nothing. Provisioning installs `tailscaled` from
Tailscale's apt repository; the guest keeps the Mac's resolver and takes no
routes. See the [design](../design/agent-vm.md#tailnet-node).

Turning it on takes four steps:

1. In homelab, apply the policy and allow its OAuth client `tag:agent-vm`
   (homelab's `docs/runbooks/setup-tailscale.md`).
2. After `just switch`, restart the VM so that provisioning installs
   Tailscale: `just agent-vm-restart`.
   `ssh agent-vm systemctl is-active tailscaled` then prints `active`.
3. Enrol the node from the homelab checkout. The key goes from stdin to a
   private file in the guest and is never stored; without a key the recipe
   stops instead of starting an interactive login.

   ```sh
   just tailnet-auth-key tag:agent-vm "agent VM" \
     | just -f ~/prog/nix-config/justfile agent-vm-tailnet-enrol
   ```

4. Turn on the guest's tailnet services in a private Home Manager module,
   `agentVmModules = [ { agentVm.tailnet.enable = true; } ];` in the host
   file, then run `just agent-vm-apply`. They stay off until the node is
   enrolled, because Rex does not start while its tailnet listener cannot
   reach `tailscaled`.

A VM recreated with `just agent-vm-recreate` is the same node and needs none
of this again. Without a saved identity it is a new node: remove `agent-vm`
in the Tailscale console, turn the services off, and repeat steps 2 to 4.

### T3 Code

The `t3code` user service runs the newest T3 runtime that the desktop app
installed in `~/.t3` and publishes it at `https://agent-vm.<tailnet>.ts.net`.
The desktop app's SSH environment reuses this server, so the Mac and the
iPhone see the same threads.

With the tailnet services on, guest shells and services bypass the credential
proxy for `.ts.net`. T3 Code checks its own published address, and the Mac's
proxy refuses private addresses. The tailnet policy still keeps the node from
reaching any other one.

The service starts only if it owns `~/.t3`. A server the desktop app started
earlier keeps it, and the service then stays stopped. To hand over, run
`just agent-vm-t3-restart` on the Mac. It stops that server, which interrupts
its running turns, and restarts the service.

A fresh VM has no runtime until the desktop app first connects over SSH; hand
over the same way afterwards. After a desktop app update, connect once over
SSH, which installs the new runtime, then run `just agent-vm-t3-restart`.
Until then the apps report a version mismatch.

Pair the iPhone, then scan the code in the T3 Code app:

```sh
just agent-vm-t3-pair
```

A recreated VM signs sessions with a new key, so the app reports that the
VM "did not accept this device" until the phone pairs again. Setup and
`just agent-vm-t3-restart` print the code once on a new VM, as soon as its
T3 Code service runs. The code needs no answer, so ignore it to skip
pairing and run `just agent-vm-t3-pair` later.

### Rex on the iPhone

The Rex server also listens on `tailnet://:7297` and admits every caller the
tailnet policy lets in, because a tagged node has no owner. Home Manager does
not restart Rex for the new listener: run `systemctl --user restart rex` in
the VM after step 4, which ends the running Rex sessions. In the Rex app, add
the host `http://<agent-vm tailnet address>:7297` (`tailscale ip -4` in the
VM).

## Recipes

| Recipe | Effect |
| --- | --- |
| `just agent-vm-start` | Start the VM, creating it on first use. |
| `just agent-vm-stop` | Shut it down, keeping its disk. |
| `just agent-vm-restart` | Stop and start it. |
| `just agent-vm-destroy` | Save the VM's identity, then delete the VM and its disk. |
| `just agent-vm-setup [SERVICES]` | Start the VM, wait for first boot, restore its identity, apply the guest config, grant proxy services, check the fence and hand T3 Code and Rex to their services. |
| `just agent-vm-recreate [SERVICES]` | Destroy the VM, then set up a fresh one with the same identity. |
| `just agent-vm-tailnet-enrol` | Enrol the VM as the tagged tailnet node `agent-vm`; reads a key from stdin. |
| `just agent-vm-t3-restart` | Restart the VM's T3 Code server on the newest runtime, taking over from the desktop app's. |
| `just agent-vm-rex-restart` | Hand Rex over to its service when a server the Mac app started holds the socket. Ends the terminals in that server; does nothing while the service runs. |
| `agent-vm-limactl ARGS...` | Run `limactl` as the VM's service account, such as `agent-vm-limactl list`. |

## Sizing

Set `agentVm.cpus`, `agentVm.memory`, `agentVm.disk` and `agentVm.sshPort` in
a private darwin module in the host file's `darwinModules`. The defaults are 8
CPUs, 12 GiB of memory, a 50 GiB disk and port 2223. The disk image is sparse,
and `disk` bounds it.

## Credentials

`just agent-vm-proxy` writes a client token to `~/.config/agent-proxy/token`.
The guest uses placeholder credentials, including a stand-in Codex
`auth.json`. The Mac proxy terminates TLS, injects service credentials and
logs requests. The guest trusts the proxy CA. Hosted MCP OAuth tokens are
an [exception](#mcp-servers).

Pi and OpenCode default to [OpenCode Go](config.md#opencode-go), as on the
Mac. In the VM, the proxy's `opencode-go` service adds the key. The guest's
Agent Hub MCP header and `agentctl` token file contain placeholders; the Mac
proxy replaces the header on the hub's MCP routes.

A reverse SSH tunnel keeps the proxy on the Mac's loopback interface.
Without the token file, new guest shells use direct internet access without
proxy logins. To rotate the token, run `agent-proxy client rm agent-vm` on
the Mac and rerun `just agent-vm-proxy` with the full service list.

## MCP servers

Claude Code, Codex, Pi, OpenCode and Antigravity CLI share the workstation's
[Playwright and language servers](config.md#browser-and-language-tools).
Playwright runs in the guest and can reach a development server on the
guest's loopback interface. The guest also registers GitHits and
`agent-hub`, the hosted gateway at `https://mcp.lab.vartiainen.io/mcp`, in
every client. Both entries send the header `Authorization: Bearer
proxy-managed`. The Mac proxy replaces it on the hub's `/mcp` and `/mcp/*`
routes and on `mcp.githits.com`, where it holds the GitHits OAuth login
(`agent-proxy service login githits`), so the guest clients skip their own
sign-in. OpenCode's entry also sets `oauth: false`. The guest also installs `agentctl` with
`~/.config/agent-hub/config.json` pointing at
`https://mcp.lab.vartiainen.io/mcp/machine` and a placeholder token file, so
`agentctl` runs in hosted mode as machine `agent-vm` for hooks and
`step run`. Project servers in a repository's `.mcp.json`,
`.codex/config.toml` or `.pi/mcp.json` work as on the Mac when their command
exists in the guest, which has `mcp-nixos`, `node`/`npx`, `uv`/`uvx` and `bun`.

OAuth sign-in for another hosted server runs in the guest and stores that server's
token there, the one exception to the rule above. Its callback goes to a
loopback port in the guest, so paste the callback URL into the client when it
offers that, or [forward the port](#daily-use) while signing in.

The guest reaches private services only through the proxy. The allowlist
includes Forgejo, the `nixos` MCP server and Agent Hub. The Mac service reads a
Nix-generated configuration and ignores `~/.config/agent-proxy/config.toml`.
Define hostnames in
[lab.nix](../../nix/modules/home/programs/ai/agent-vm/lab.nix), add them to
`proxy.allow_private` in [proxy.nix](../../nix/modules/home/programs/ai/agent-vm/proxy.nix)
and run `just switch` on the Mac. For token authentication, add an
`Authorization` injection rule and store the secret with
`agent-proxy secret set NAME`. The proxy replaces the guest's header.

## Forge

Git rewrites Forgejo and GitHub SSH remotes to HTTPS. The guest has no SSH
key. On the Mac, store a scoped Forgejo token and grant the service. Include
any other services you want to keep.

```sh
agent-proxy secret set forgejo
just agent-vm-proxy claude-code,codex,opencode-go,forgejo,agent-hub
```

The proxy sends the Forgejo token only to `/api/v1/*` and Git smart
HTTP. Public package reads stay anonymous because Forgejo rejects tokens
without `read:package` on `/api/packages/*`. Private packages need that
scope and a matching proxy rule.

Do not run `fj auth login` in the guest. The proxy handles authentication.
The guest's `fj` key file holds a placeholder token, because T3 Code reads
the token from that file. The proxy replaces it on the wire.
`fj` uses the repository remote or `FJ_FALLBACK_HOST` outside a checkout.

To check from the guest after `just agent-vm-apply` and a new shell:

```sh
fj whoami
fj repo view OWNER/REPO
pnpm view @platform/ui version   # with the project's registry settings
```

## Skills

The VM installs the `dev-workflow`, `workstation` and `agent-hub` plugins from
the pinned `agent-skills` input. Claude Code and Codex use the marketplace at
`~/.local/share/agent-skills`. Antigravity, OpenCode and Pi read links in
`~/.agents/skills`: the same reviewed selection as the Mac's Pi, minus
`mac-disk-cleanup`, which needs macOS host tools, plus the `agent-hub` skill
from the `agent-hub` input. Claude reads the same Agent Hub skill from
`~/.claude/skills`. Codex disables those links to avoid duplicates with its
plugins, and also disables its bundled system skills like the Mac.

The VM's clients report sessions, activity and shell commands to the hosted
Agent Hub through `agentctl` in hosted mode: Claude Code and Codex use the
`agent-hub` plugin's hooks, Pi its extension, OpenCode its plugin and
Antigravity its managed hooks. Unlike the Mac, they have no sandbox, so the
Pi extension and OpenCode plugin call the guest's `agentctl` directly instead
of a launchd hook socket. The plugin's hook commands use the guest's
`agentctl` because standalone Home Manager has no `/etc/profiles/per-user`
profile.

Run `just up agent-skills` and then `just agent-vm-apply`. If plugin
installation fails, activation prints a warning and a command to retry.

## Troubleshooting

- `/var/log/agent-vm.log` holds the daemon output, including the provision
  script. The VM belongs to the service account `_agentvm`, so use
  `agent-vm-limactl` rather than `limactl`.
- If `just agent-vm-start` hangs, check
  `sudo launchctl print system/org.nixos.agent-vm`. A state of
  `spawn scheduled` with last exit code 78 means launchd marked the program
  missing. Reload the daemon with
  `sudo launchctl bootout system/org.nixos.agent-vm` and
  `sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.agent-vm.plist`.
- A recreated VM has a new host key. `just agent-vm-destroy` removes
  `~/.ssh/known_hosts.agent-vm`, and the SSH block accepts a new key.
- If an agent in T3 Code or Rex cannot reach the Nix daemon or Docker while
  an SSH shell can, the user services lack the `nix-users` and `docker`
  groups. Run `just agent-vm-restart`; a restarted VM starts them with the
  groups.
- If `just agent-vm-check` reports a reachable private address, pause agent
  work and save open files. Run `just agent-vm-restart` to reload the pf
  rules. Run `just agent-vm-check` again before resuming.
- The proxy tunnel is the launchd user agent `agent-vm-proxy-tunnel`. It
  reconnects on its own. While it is down, tools in the guest that use the
  proxy have no internet.
