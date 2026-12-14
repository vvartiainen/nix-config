# Set up the agents' SSH key

Claude's pushes to SSH remotes can authenticate as the Forgejo `agent` account.
Grant it access only to the repositories it needs and protect `main`.
Claude, Codex and Pi use the [HTTPS token](forge-token.md) for Forgejo reads.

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
         { vault = "Agents"; }
       ];
       agentSsh.publicKey = "ssh-ed25519 AAAA...";
     }
   ];
   ```

3. Make `Include ~/.ssh/agent-identity.conf` the first line of
   `~/.ssh/config`, before any `Host` or `Match` line.
4. Add the public key to the Forgejo `agent` user as an **authentication**
   key. Sign in as `agent`, then go to **Settings → SSH / GPG Keys → Add
   key**.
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

The identity defaults to the Forgejo host. Set `agentSsh.hosts` in host data
to change the matching hosts.
