# Agent VM

A Linux VM on the Mac where the coding agents run without permission prompts.
The VM is the boundary: it reaches neither the Mac, its local network nor the
tailnet, and it holds no credentials. The [design note](../design/agent-vm.md)
explains why; the Mac sandboxes are in [agent permissions](permissions.md).

## Setup

The Mac needs read access to the `agent-hub`, `agent-secret-proxy` and
`agent-skills` repositories on Forgejo over SSH. Opt in, then switch:

```nix
# ~/.config/nix-config-host/default.nix
agentVm = true;
```

```sh
just switch
just agent-vm-apply
just agent-vm-proxy
just agent-vm-check
```

The launchd daemon `org.nixos.agent-vm` creates and starts the VM when it
loads, so the switch starts it. The first start downloads the Ubuntu image and
provisions the guest, which takes a few minutes; the log is
`/var/log/agent-vm.log`.

`just agent-vm-apply` evaluates `homeConfigurations.agent-vm` on the Mac,
copies the derivation over SSH and builds it in the guest. The first run takes
3 to 10 minutes and about 9 GB of Nix store.

`just agent-vm-proxy` grants credential proxy services. It defaults to
`claude-code,codex` and takes a comma-separated list. Each run replaces the
client's whole service list, so name every service the guest needs, for
example `just agent-vm-proxy claude-code,codex,deepseek,forgejo`. Leaving one
out revokes it. Each service needs its secret in agent-proxy on the Mac; add
one with `agent-proxy setup --services NAME`. Pi defaults to DeepSeek, so it
needs the `deepseek` service; the forge needs `forgejo` and `github` needs
`github`.

Antigravity CLI (`agy`) uses a Gemini API key through the `gemini` service
instead of a Google sign-in, which would need a keyring and keep a real token
in the guest. Create a key in Google AI Studio, store it on the Mac and grant
the service:

```sh
agent-proxy setup --services gemini
just agent-vm-proxy claude-code,codex,deepseek,forgejo,gemini
```

Run `just agent-vm-proxy-ui` on the Mac and open the full URL printed in the
terminal, including `#token=…`. The UI connects to the Mac's running proxy.
Look for `agent-vm` in **Clients** or inspect its traffic in **Requests**.

After switching to the updated system, the recipe runs the UI from the same
revision as the active proxy. The first launch for each source revision or
Node.js version installs the locked npm dependencies in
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
name is not in its list. T3 installs and starts its own server in the guest,
and the environment appears as `lima-agent`, the guest's hostname. Do not use
"Link a machine" for it: the guest has no address another machine can reach.

Guest ports are not forwarded to the Mac. To open a guest service in a Mac
browser, forward it: `ssh -L 8080:127.0.0.1:8080 agent-vm`.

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

## Recipes

| Recipe | Effect |
| --- | --- |
| `just agent-vm-start` | Start the VM, creating it on first use. |
| `just agent-vm-stop` | Shut it down, keeping its disk. |
| `just agent-vm-destroy` | Delete the VM and its disk; rerun the setup steps. |
| `agent-vm-limactl ARGS...` | Run `limactl` as the VM's service account, such as `agent-vm-limactl list`. |

## Sizing

Set `agentVm.cpus`, `agentVm.memory`, `agentVm.disk` and `agentVm.sshPort` in
a private darwin module in the host file's `darwinModules`. The defaults are 8
CPUs, 12 GiB of memory, a 50 GiB disk and port 2223. The disk image is sparse,
and `disk` bounds it.

## Credentials

The guest holds no real credentials: a proxy client token in
`~/.config/agent-proxy/token`, which `just agent-vm-proxy` writes, and
placeholder values in its environment. agent-proxy on the Mac injects the real
tokens into the matching requests and logs each one. The guest trusts the
proxy CA because the proxy intercepts TLS. Without the token file its shell
exports none of it, and the guest has direct internet and no logins.

The placeholders stand in for the Claude subscription token (Claude Code and
Pi), the DeepSeek and Gemini API keys and the GitHub token; Codex fetches a
stand-in `auth.json`. Each works once `just agent-vm-proxy` grants its
service. Pi and OpenCode use the DeepSeek key and `deepseek/deepseek-flash`
in place of the Mac's OpenCode Go default, and Antigravity CLI uses the Gemini
key.

The proxy reaches the guest over a reverse SSH tunnel from the Mac, so it stays
on the Mac's loopback. `agent-proxy client rm agent-vm` deletes the client and
its token; the next `just agent-vm-proxy` issues a new one.

## MCP servers

Claude Code, Codex, Pi, OpenCode and Antigravity CLI share the workstation's
[Playwright and language servers](config.md#browser-and-language-tools).
Playwright runs in the guest and can reach a development server on the
guest's loopback interface. The guest also registers GitHits, a hosted server
with OAuth. Project servers in a repository's `.mcp.json`,
`.codex/config.toml` or `.pi/mcp.json` work as on the Mac when their command
exists in the guest, which has `mcp-nixos`, `node`/`npx`, `uv`/`uvx` and `bun`.

OAuth sign-in for a hosted server runs in the guest and stores that server's
token there, the one exception to the rule above. Its callback goes to a
loopback port in the guest, so paste the callback URL into the client when it
offers that, or [forward the port](#daily-use) while signing in.

Servers on a private network are unreachable by design. The ones the guest
may use are named in
[lab.nix](../../nix/modules/home/programs/ai/agent-vm/lab.nix): the Mac's
module generates the proxy config from it, with the hosts in
`proxy.allow_private`, and the guest registers the `nixos` MCP server. That
generated file replaces `~/.config/agent-proxy/config.toml`, so add a host or
a service there, in
[agent-vm.nix](../../nix/modules/darwin/programs/agent-vm.nix), and run
`just switch`. A server that needs a token also needs a service with an
`Authorization` inject rule and a secret from `agent-proxy secret set NAME`.
The guest never sees it: the proxy strips the client's auth header and sets
its own.

## Forge

The guest has no SSH key and cannot reach the forge directly. Git rewrites
the forge's SSH remotes, and GitHub's, to HTTPS, and the proxy adds the forge
token to those requests. Store a token once and grant the service:

```sh
agent-proxy secret set forgejo
just agent-vm-proxy claude-code,codex,deepseek,forgejo
```

The proxy sends the token only on the REST API (`/api/v1/*`) and on git smart
HTTP. It leaves the package registry (`/api/packages/*`) alone, which allows
anonymous reads: Forgejo answers 401 to a token without `read:package` instead
of treating the request as anonymous. So `pnpm install` of a package from the
registry needs no token and works whether or not `forgejo` is granted. The rule is in
[proxy.nix](../../nix/modules/home/programs/ai/agent-vm/proxy.nix) and replaces
the proxy's built-in `forgejo` rules, which cover all of `/api/*`. A private
package would need `read:package` on the token and a rule that sends it.

`fj` is installed in the guest with no stored login. Without one it sends no
credentials, and the proxy adds the token, so `fj` works as the token's
account. The guest sets `FJ_FALLBACK_HOST` for use outside a repository;
inside one, `fj` takes the host from the remote. Do not run `fj auth login`
there: it would store a real token in the guest.

To check from the guest after `just agent-vm-apply` and a new shell:

```sh
fj whoami
fj repo view OWNER/REPO
pnpm view @platform/ui version   # with the project's registry settings
```

The token decides what agents in the VM can do on the forge, so use a scoped
one.

## Skills

The guest installs the `dev-workflow` plugin of the `ville-skills`
marketplace at the revision that `flake.lock` pins for the `agent-skills`
input: Claude Code and Codex through their plugin CLIs at activation.
Antigravity CLI, OpenCode and Pi read the plugin's skills from links in
`~/.agents/skills`; Codex reads that directory too, so its config turns those
copies off. Only `dev-workflow` is installed; the Mac-only `workstation`
plugin stays out.

Claude Code and Codex read the checkout through
`~/.local/share/agent-skills`, a home path that does not move when the pin
does, so their own record or cached copy points at the current revision after
an update.

Update with `just up agent-skills` and then `just agent-vm-apply`,
which gives the guest the skills the Mac's orchestrator reads. An activation
that cannot install the plugin warns and prints the command to run by hand;
it never fails.

## Troubleshooting

- `/var/log/agent-vm.log` holds the daemon output, including the provision
  script. The VM belongs to the service account `_agentvm`, so use
  `agent-vm-limactl` rather than `limactl`.
- If `just agent-vm-start` hangs, check
  `sudo launchctl print system/org.nixos.agent-vm`. A state of
  `spawn scheduled` with last exit code 78 means launchd marked the program
  missing, as it did at boot before the daemon waited for the Nix volume.
  Reload the daemon with `sudo launchctl bootout system/org.nixos.agent-vm`
  and `sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.agent-vm.plist`.
- A recreated VM has a new host key. `just agent-vm-destroy` removes
  `~/.ssh/known_hosts.agent-vm`, and the SSH block accepts a new key.
- A failed `just agent-vm-check` means the fence is gone, for example after
  another tool flushed pf anchors. `just agent-vm-start` loads the rules again,
  because the daemon does that before it starts the VM.
- The proxy tunnel is the launchd user agent `agent-vm-proxy-tunnel`. It
  reconnects on its own. While it is down, tools in the guest that use the
  proxy have no internet.
