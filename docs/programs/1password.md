# 1Password

`nix/modules/darwin/programs/onepassword.nix` points `SSH_AUTH_SOCK` at the
1Password SSH agent, signs Git commits and tags through `op-ssh-sign` and
writes the agent's `agent.toml`. `op` comes from Homebrew; the app is
installed by hand.

## Host values

Keys, items and vaults are host facts. Set them in a home module in
[host data](../design/host-data.md); with neither set, the module only sets
`SSH_AUTH_SOCK`.

```nix
homeModules = [
  {
    programs.onepassword = {
      # Public key of the signing item, as shown in 1Password.
      signingKey = "ssh-ed25519 AAAA...";
      # [[ssh-keys]] entries in the order the agent offers them.
      sshAgent.keys = [
        { item = "GitHub"; vault = "Private"; }
        { vault = "Work"; account = "example.1password.com"; }
      ];
    };
  }
];
```

`signingKey` sets `gpg.format = ssh`, the 1Password signer and
`commit.gpgSign`/`tag.gpgSign`, and writes `~/.config/git/allowed_signers`
for the Git email so `git log --show-signature` verifies locally.

`sshAgent.keys` is copied to `~/.config/1Password/ssh/agent.toml` on each
switch as a regular file, since the app also writes it. A changed file is kept
as `agent.toml.backup-before-nix`. An empty list leaves the file alone.

## Manual steps

In the 1Password app:

1. Settings → Developer: turn on **Use the SSH agent**.
2. Lock and unlock 1Password after the first `agent.toml` switch.
3. Add the public key to GitHub and Forgejo as a **signing** key, not only an
   authentication key, so the forges show commits as verified.

Check after applying:

```sh
ssh-add -l
git commit --allow-empty -m "signing test"
git log --show-signature -1
```

## Agents

Agent sessions set `commit.gpgSign=false` and `tag.gpgSign=false` through
`GIT_CONFIG_*`, so agent commits are unsigned and never wait on a Touch ID
prompt. The repository test runner and `agent-git` also use
`GIT_CONFIG_GLOBAL=/dev/null`. A 1Password prompt names the requesting app:
`git` or `op-ssh-sign` means signing, `ssh` or `nix` means an SSH connection
such as a `git+ssh` flake input.

Claude and Codex authenticate to the forge with the agents' own key from an
agents-only vault. List that vault last in `sshAgent.keys`; see the
[agent SSH key runbook](../runbooks/agent-ssh-key.md).

## SSH client

`SSH_AUTH_SOCK` stays global instead of an `IdentityAgent` in
`~/.ssh/config`: yazi SFTP and the Pi sandbox read the variable, not the SSH
config. Remote builds go through the Nix daemon as root with the
builders' own keys, so they do not use this agent. For a host that should
skip 1Password, add `IdentityAgent none` to its block in `~/.ssh/config`, or
`IdentityFile` with the downloaded public key and `IdentitiesOnly yes` to pick
one key.

## Shell plugins

1Password CLI shell plugins are not configured. `op plugin init` is
interactive and keeps its state under `~/.config/op`, and `plugins.sh` works
by aliasing tools such as `gh`. Agent shells start from the user's shell
profile, where `~/.config/op` is unreadable in the sandbox, so the aliases
would break `gh` there or prompt outside it.
