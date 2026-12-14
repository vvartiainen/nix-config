# Create or rotate the agent forge token

Claude, Codex and Pi share a dedicated Forgejo HTTPS token for Git reads
and `fj`. In agent sessions the macOS `fj` launcher selects the agent home.
Your personal terminal keeps its normal login. Token scopes determine what
every client can do, including writes. Changing the launcher leaves existing
token scopes unchanged.

1. In Forgejo, open **Settings → Applications → Generate new token**:
   - **Repository access**: **Specific repositories**, only those agents may
     access.
   - For a read-only pilot, grant `read:repository` and `read:issue` on a
     disposable repository. Without repository-restricted tokens, use a bot
     with read access only to the required repositories.

   A read-only token disables Codex and Pi pushes and agent `fj` writes.
   Keep the existing login until a separately approved publishing path works.
   Claude can still push to SSH remotes using the agent SSH key.
2. From a regular terminal, register it in the agent home. Paste the token when prompted.

   ```sh
   HOME=~/.local/share/agent-forge fj auth add-token --host https://git.lab.vartiainen.io
   ```

3. After applying the configuration, start fresh Claude, Codex and Pi sessions
   in an authorised checkout. Substitute the pilot repository as needed.

   ```sh
   fj pr search -r git.lab.vartiainen.io/ville/nix-config
   git remote get-url origin
   git ls-remote origin HEAD
   ```

4. When rotating, delete the old token in Forgejo. To revoke agent access only,
   delete the agent token; your own login keeps working.
