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
  # Enable only if the checkout named by the agent-skills input is present,
  # for the agent VM.
  agentVm = false;
  agentModelsMarkdown = ''
    | Role | Provider | Model ID | Effort |
    | --- | --- | --- | --- |
    | Primary orchestrator | Claude | `model-id` | Medium |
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
on a local network. They are evaluated for `aarch64-linux`.

`agentVm` also needs the checkout the `agent-skills` input names, at
`~/prog/agent-skills`, to evaluate `homeConfigurations.agent-vm` at all: that
is where the guest's `ville-skills` marketplace comes from. The same is true
of the public fixture, which sets `agentVm = true`. Both also need read access
to the Forgejo repositories of the `agent-hub` and `agent-secret-proxy`
sources. Leave both flags false on a Mac without Forgejo access.
`agentHub` selects Agent Hub alone. `agentVm` selects both repositories.
Their revisions are pinned in `flake.nix`. To update either one, change its
`rev` there and run the fixture checks. Each uses its own flake lock.

## How it is passed in

The `host` input defaults to a stub that fails. The `just` recipes pass the
real directory; use the same flag with raw `nix` or `darwin-rebuild`:

```sh
--override-input host "path:$HOME/.config/nix-config-host"
```

Stage new repository files before evaluating the Git flake. `<HOSTNAME>`
in recipes is `hostName` and defaults to `HOST` or the current hostname.

## Public fixture

`nix/fixtures/host` holds synthetic host data for agent evaluation and builds,
covering public configuration only. Never activate it. The commands are in
[AGENTS.md](../../AGENTS.md#validation-commands-no-apply).
