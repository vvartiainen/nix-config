# Host data

The public flake holds no machine identity. Each Mac keeps its user name, host
name, repository path, hardware facts and private modules outside the repo in
`~/.config/nix-config-host/`, which becomes the flake's `host` input, so the
repository stays publishable. Never commit real hostnames, usernames or
work-specific configuration.

## The host file

`~/.config/nix-config-host/default.nix`:

```nix
{
  userName = "your-user";
  hostName = "YOUR-HOSTNAME"; # also the darwinConfigurations name
  repoRoot = "/Users/your-user/prog/nix-config";
  nestedVirtualization = true; # M3+ and macOS 15+; false on older Macs
  # Enable to install Agent Hub's agentctl and its agent monitoring.
  agentHub = false;
  # Enable the agent VM and fetch its private sources from Forgejo.
  agentVm = false;
  agentModelsMarkdown = ''
    | Role | Provider | Model ID | Effort |
    | --- | --- | --- | --- |
    | Research and mapping | Pi | `opencode-go/deepseek-v4.1-flash` | High |
    | Routine implementation | Pi | `opencode-go/deepseek-v4.1-flash` | High |
    | UI and complex implementation | Claude | `claude-opus-5-5` | High |
  '';
  darwinModules = [ ];
  homeModules = [
    ./zen-work.nix # optional private module
    {
      # SFTP hosts for yazi (`yy sftp://my-server`); auth via SSH_AUTH_SOCK.
      programs.yazi.vfs.sftp.my-server = {
        host = "203.0.113.10";
        user = "me";
        port = 22;
      };
    }
  ];
}
```

`just init-host <HOSTNAME>` creates the host file. Add
`agentModelsMarkdown` as described in the
[model and effort policy](../agents/config.md#model-and-effort-policy) before
the first switch.

`agentVmModules` is a list of Home Manager modules that only the
[agent VM](../agents/agent-vm.md) uses, for private things such as MCP servers
on a local network. They are evaluated for `agentVmSystem`, which defaults to
`aarch64-linux`; a [Windows PC](../agents/agent-vm-wsl.md) sets `x86_64-linux`.

Leave both flags false on a Mac without Forgejo access. `agentHub` selects
Agent Hub alone. `agentVm` selects Agent Hub, the secret proxy and the skills
marketplace. The fixture enables both flags. All three are ordinary flake
inputs fetched over SSH and locked in `flake.lock`. Nix fetches a locked input
only when evaluation uses it, so a Mac with both flags off never contacts
Forgejo. A bare `just up` likewise updates only the private inputs that the
host data selects; naming an input updates it regardless.

## How it is passed in

The `host` input defaults to a stub that fails. The `just` recipes pass the
real directory; use the same flag with raw `nix` or `darwin-rebuild`:

```sh
--override-input host "path:$HOME/.config/nix-config-host"
```

Stage new repository files before evaluating the Git flake. The `<HOSTNAME>`
argument selects the host file’s `hostName`. It defaults to `HOST` or the
current hostname.

## Public fixture

`nix/fixtures/host` holds synthetic host data for agent evaluation and builds,
covering public configuration only. Never activate it. The commands are in
[AGENTS.md](../../AGENTS.md#validation-commands-no-apply).
