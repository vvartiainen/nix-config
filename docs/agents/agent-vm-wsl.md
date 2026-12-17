# Agent VM on a Windows PC

On a Windows PC the agent VM is a WSL 2 distribution, `agent-vm`, with the
same Home Manager configuration as the [VM on the Mac](agent-vm.md). Hyper-V
would give a real VM, but turning it on breaks kernel anti-cheat, so this
page describes a weaker boundary: read [the limits](#limits) first.

Credentials come from the homelab's hosted credential proxy and Agent Hub
instead of a proxy on the PC, so no real token is stored on the PC.

## How it differs from the Mac

| | Mac | Windows PC |
| --- | --- | --- |
| Guest | Lima VM, `aarch64-linux` | WSL 2 distribution, `x86_64-linux` |
| Commands | `just agent-vm-*` | `agent-vm COMMAND` (PowerShell) |
| Evaluation | on the Mac, copied over SSH | in the guest, from sources Windows syncs |
| Fence | pf rules for the VM's service account | Hyper-V firewall rules for all of WSL |
| Credential proxy | on the Mac, through a reverse tunnel | hosted in the homelab, over the LAN |
| SSH | port 2223 on the Mac's loopback | no port: `sshd -i` on a pipe |

Windows has no Nix, and the guest has no Forgejo key. `agent-vm` therefore
copies three things into the guest before each build: this checkout as a Git
tree (uncommitted and untracked files included), the host data, and the
private flake inputs at their locked revisions, which it fetches on Windows
with your SSH key into `%LOCALAPPDATA%\nix-config\inputs`.

## Setup

Windows 11 with WSL 2, Git and OpenSSH, and read access to the private
Forgejo repositories over SSH. Clone this repository and create the host
data in `%USERPROFILE%\.config\nix-config-host\default.nix`:

```nix
{
  userName = "agent";
  hostName = "MY-PC";
  repoRoot = "/var/lib/nix-config-src/nix-config"; # unused on Windows
  nestedVirtualization = false;
  agentVm = true;
  agentVmSystem = "x86_64-linux";
  agentModelsMarkdown = ''
    ...
  '';
  agentVmModules = [
    {
      agentVm = {
        wsl = true;
        proxy = {
          host = "192.168.88.16"; # the hosted proxy
          client = "agent-vm-pc";
        };
      };
    }
  ];
}
```

Then, from the checkout:

```powershell
nix\scripts\wsl\agent-vm.cmd setup   # guest, SSH entry, logon task, PATH
agent-vm apply                       # in a new shell; 10 to 20 minutes at first
agent-vm fence                       # one elevation prompt
agent-vm check
```

`setup` installs Ubuntu as the distribution `agent-vm`, creates the user
`agent`, turns off Windows interop and drive mounts, runs the Mac guest's
[provision script](../../nix/modules/darwin/programs/agent-vm/provision.sh),
writes a `Host agent-vm` block to `~/.ssh/config` with its own key, registers
a logon task that starts the guest, and adds the script directory to your
`PATH`.

## Credentials

The homelab's `agent-proxy` holds the logins; its setup for this client is in
the homelab repository (`docs/services/agent-proxy.md`). Hand the guest its
client token without storing it on the PC:

```powershell
ssh ville@minipc agent-proxy --socket /run/agent-proxy/admin.sock client token agent-vm-pc | agent-vm proxy
```

`agent-vm proxy` writes the token to `~/.config/agent-proxy/token` in the
guest, installs the proxy's CA and fetches the stand-in Codex login. It
prints the CA's fingerprint; compare it with `agent-proxy ca export` on the
proxy host, because the CA arrives over plain HTTP. Run alone, it asks for a
token to paste, for one minted on another machine; press Enter there to
refresh the CA and the Codex login with the token the guest has.

The hop from the PC to the proxy is plain HTTP on the LAN, so the token is
readable on the wire. The proxy accepts it only from the PC's address.
A T3 Code server that was already running keeps its old environment: after
the first token, or after the proxy grants another service, run
`agent-vm t3-restart` so that its providers see the credentials.

Without a token file, new guest shells use direct internet access without
proxy logins.

The guest shares the hosted proxy's Claude and Codex logins with the
homelab's agent containers and acts on Forgejo as the `agent` bot. Services
the hosted proxy lacks (`opencode-go` for Pi and OpenCode, `gemini` for
Antigravity) do not work until they are added there.

## Daily use

`ssh agent-vm` or `agent-vm shell` opens a shell. Clone repositories inside
the guest, under `/home/agent`, over HTTPS. Docker and Compose work.

For T3 Code, add an SSH environment with the host `agent-vm`, leaving the
user and port empty. Forward a guest port with
`ssh -L 8080:127.0.0.1:8080 agent-vm`; WSL also forwards the guest's
loopback ports to Windows on its own.

| Command | Effect |
| --- | --- |
| `agent-vm apply` | Build this checkout's guest configuration in the guest and activate it. |
| `agent-vm proxy` | Install the proxy token from stdin, the CA and the Codex stand-in. |
| `agent-vm t3-restart` | Restart the guest's T3 Code server; it interrupts running turns. |
| `agent-vm fence` | Install the fence; `agent-vm unfence` removes it. |
| `agent-vm check` | Verify the fence from the guest. Extra `HOST:PORT` arguments are private targets that must be blocked. |
| `agent-vm start` | Start the guest and keep it running. |
| `agent-vm stop` | Shut it down, keeping its disk. |
| `agent-vm restart` | Stop and start it. |
| `agent-vm destroy --yes` | Delete the guest and its disk; rerun the setup steps. |

## Fence

`agent-vm fence` refuses connections from WSL to everything that is not
public, in two layers, and `agent-vm check` verifies both from inside the
guest:

- Hyper-V firewall rules named `agent-vm-fence-*` block private, link-local,
  CGNAT and tailnet, and multicast addresses. One hole stays open: the
  credential proxy's address and port from `agentVm.proxy`.
- Windows Firewall rules named `agent-vm-hostfence-*` block the PC itself.
  The Hyper-V rules do not cover it: WSL's NAT gives a connection to the
  PC's LAN or tailnet address that same address as its source, so Windows
  sees local traffic. One rule per address of the PC refuses that pair, and
  one refuses everything arriving on WSL's adapter.

The rules persist across restarts. The PC's addresses are read when the
fence is installed, so run `agent-vm fence` again after the PC's LAN or
tailnet address changes; `agent-vm check` fails until then.

## Limits

- **WSL is not a security boundary.** Root in the guest can mount the
  Windows drives and turn interop back on, and `agent` has `sudo`. The
  settings stop accidents and careless tools, not a process that sets out to
  reach Windows.
- **The fence covers every WSL distribution**, because they share one VM
  and one network. Other distributions and Podman's machine lose access to
  the LAN and the tailnet while it is installed.
- **Distributions share a loopback interface**, so the guest reaches
  services that other distributions bind to `127.0.0.1`. WSL forwards the
  guest's loopback ports to Windows; the fence does not change that.
- The guest resolves private names but cannot connect to them.
- The fence does not filter traffic inside the WSL VM, or from Windows
  programs.

## Troubleshooting

- `agent-vm fence` prints the installed rules. If `agent-vm check` reports a
  reachable private address, pause agent work and run `agent-vm fence` again.
- WSL stops a distribution without a process started from Windows, even with
  systemd services running. `agent-vm start` holds one open; if the guest's
  user services stop on their own, run it again.
- A recreated guest has a new host key. `agent-vm destroy --yes` removes
  `~/.ssh/known_hosts.agent-vm`.
