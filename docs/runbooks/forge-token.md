# Create or rotate the agent Forgejo token

Claude Code, Codex and Pi share one agent login for `fj` and HTTPS Git on
the Mac. The launcher selects a separate home for agent sessions. Keep your
personal login in its normal home. The Agent Hub gateway has its own upstream
credential. Changing the Mac login has no effect on MCP access.

## Owner steps

1. Open [Forgejo applications](https://git.lab.vartiainen.io/user/settings/applications)
   in your browser. Check the existing agent token's repository selection and
   scopes if shown. A 404 from `fj` and 403 from Git on a known private repo
   can indicate a missing grant. Check the account's own access too.
2. Choose **Generate new token** and give it a distinct name. Under
   **Specific repositories**, select **every repository owned by ville**,
   including private and archived repositories. Check the full owner list,
   including at least these repositories from the December 2026 audit.

   - `ville/homelab`, `ville/nix-config`, `ville/agent-server`
   - `ville/agent-hub`, `ville/agent-secret-proxy`, `ville/agent-sandbox`
   - `ville/agent-skills`, `ville/platform-ui`, `ville/e2e-temporal-smoke`

   Repeat the selection when adding a repository. **All** also covers unrelated
   repositories the account can access. For automatic coverage, use it only
   with a dedicated account whose access is limited to the intended repositories.

3. Grant only `read:repository` and `read:issue`. Leave write permissions off.
   See [Forgejo access token scopes](https://forgejo.org/docs/latest/user/authentication/token-scope/).
   This disables agent `fj` writes and HTTPS pushes, including Codex and Pi
   pushes. Plan any approved publishing separately before replacing a write
   login. Claude Code can still push to SSH remotes with the agent SSH key.
4. Generate the token yourself. In a regular Mac terminal, run the following
   command and enter it on stdin. Keep it out of command arguments, chat and
   project files.

   ```sh
   HOME=~/.local/share/agent-forge fj auth add-token --host https://git.lab.vartiainen.io
   ```

5. In fresh Claude Code, Codex and Pi sessions, run each command separately.
   Expect repository metadata, an issue list (possibly empty) and a HEAD
   reference for a nonempty repository. Repeat for each selected repository,
   including one that worked before the rotation.

   ```sh
   fj repo view git.lab.vartiainen.io/ville/agent-server
   fj issue search -r git.lab.vartiainen.io/ville/agent-server
   git ls-remote https://git.lab.vartiainen.io/ville/agent-server.git HEAD
   ```

6. Revoke the old agent token in Forgejo after verification. To revoke access
   later, remove the replacement agent token there too.

For a separate gateway check, call `forgejo__repo_read` with method `get`,
owner `ville` and the repository name. Listing the authenticated user's
repositories needs `read:user`. Named checks avoid that extra scope.
