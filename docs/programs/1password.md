# 1Password

`nix/modules/home/programs/darwin/onepassword.nix` points `SSH_AUTH_SOCK` at the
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

`signingKey` enables SSH signing and local verification for your Git email.

Activation writes `~/.config/1Password/ssh/agent.toml` for a nonempty
`sshAgent.keys` list. A changed file is kept as `agent.toml.backup-before-nix`.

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

Agent commits are unsigned. Agent Git uses [HTTPS tokens](../runbooks/forge-token.md).
Direct SSH can use a dedicated identity
through the [agent SSH key setup](../runbooks/agent-ssh-key.md).

## SSH client

Yazi SFTP uses `SSH_AUTH_SOCK`. Nix builders use their own keys. To bypass
1Password for one host, set `IdentityAgent none` in its SSH config block.
