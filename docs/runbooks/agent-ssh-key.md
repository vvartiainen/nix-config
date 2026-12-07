# Set up the agents' SSH key

Claude runs `git fetch`, `pull`, `ls-remote` and approved `ssh`, `scp`,
`rsync` and `git push` on the host. With this key set up, it reaches the
forge as the Forgejo `agent` bot instead of as you. The bot has **Write** on
the homelab repositories, and branch protection keeps it from pushing to or
merging into `main`. Codex and Pi use the bot's HTTPS token, not this key;
see [agent forge token](forge-token.md).

[agent-ssh.nix](../../nix/modules/home/programs/ai/shared/agent-ssh.nix)
writes `~/.ssh/agent-identity.conf`. Every agent session sets
`NIX_CONFIG_AGENT=1`. When that variable is set and the host matches,
`ssh` offers only the agent key (`IdentitiesOnly yes`). Your own shells and
other hosts keep your keys.

1. In 1Password, create an SSH key item in a vault for agents, such as
   `Agents`. Copy its public key.
2. In [host data](../design/host-data.md), list that vault **last** in
   `sshAgent.keys`, and set the public key:

   ```nix
   homeModules = [
     {
       programs.onepassword.sshAgent.keys = [
         { vault = "Personal"; }
         { vault = "Homelab"; }
         # Last: your own sessions offer keys in this order, so an earlier
         # agent key would log you in to the forge as the bot.
         { vault = "Agents"; }
       ];
       agentSsh.publicKey = "ssh-ed25519 AAAA...";
       # Optional. Defaults to the forge host only.
       # agentSsh.hosts = [ "git.lab.vartiainen.io" "agentbox.example.ts.net" ];
     }
   ];
   ```

3. Make `Include ~/.ssh/agent-identity.conf` the first line of
   `~/.ssh/config`, before any `Host` or `Match` line. An `Include` inside a
   block applies only to that block. Coming first also puts the agent key
   ahead of any `IdentityFile` your own blocks add.
4. Add the public key to the Forgejo `agent` user as an **authentication**
   key. Sign in as `agent`, then go to **Settings → SSH / GPG Keys → Add
   key**. If you don't know its password, an administrator can set one under
   **Site administration → User accounts → agent**.
5. Apply the configuration, then lock and unlock 1Password so it rereads
   `agent.toml`.

## Check

```sh
ssh -G -p 2222 git@git.lab.vartiainen.io | grep -i identitiesonly
```

Expected output: `identitiesonly no`. Your own sessions are unchanged.

```sh
NIX_CONFIG_AGENT=1 ssh -T -p 2222 git@git.lab.vartiainen.io
```

1Password asks to approve the agent key, and Forgejo greets `agent`.

## Effects

- Agent fetches and pushes work only in repositories where the bot is a
  collaborator. The homelab OpenTofu configuration grants it on the managed
  repositories.
- Agents can't push `main`, because branch protection rejects the bot. Push
  `main` yourself, or merge the agent's branch through a pull request.
- Hosts outside `agentSsh.hosts`, such as GitHub, still get your keys after
  the usual command prompt.
