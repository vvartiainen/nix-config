# Forge tokens for agents

Claude Code, Codex, Pi and OpenCode on macOS use separate agent credentials
for GitHub and Forgejo. Git uses HTTPS for both. The Agent Hub gateway and
T3 integrations have their own credentials. The tokens can publish, so agents
push and open pull requests as you after you approve the
[prompt](../agents/permissions.md#git-and-the-forge).

These files are readable by sandboxed commands, and a prompt can be missed.
The server-side limits are the real boundary: select only the repositories
agents work in, and protect branches that must not be force-pushed or
deleted. To go back to read-only agents, replace a token with one that lacks
the write permissions.

## GitHub

Create a [fine-grained token](https://github.com/settings/personal-access-tokens/new)
for the required repositories under one resource owner. Choose an expiration
date and grant these repository permissions.

| Permission | Access | Needed for |
| --- | --- | --- |
| Contents | Read and write | `git push`, releases |
| Pull requests | Read and write | `gh pr` writes |
| Issues | Read and write | `gh issue` writes, labels |
| Actions | Read, or write to rerun and dispatch | `gh run`, `gh workflow` |
| Workflows | Read and write, optional | Pushing changes to `.github/workflows` |

Leave Administration, Secrets and account permissions off. A fine-grained
token covers one owner, so open pull requests to other people's repositories
from a regular terminal.

In a regular Mac terminal, run the following under your normal login.
Enter the GitHub account name and paste the token at the hidden prompt.
This writes JSON, which the pinned GitHub CLI reads as YAML. Keep this
directory separate from the personal CLI login.

```sh
python3 - <<'PYTHON'
import getpass
import json
import os
from pathlib import Path
import tempfile

root = Path.home() / ".local/share/agent-forge/gh"
root.mkdir(mode=0o700, parents=True, exist_ok=True)
with open("/dev/tty") as tty:
    print("GitHub account: ", end="", flush=True)
    user = tty.readline().strip()
token = getpass.getpass("Agent GitHub token: ")
if not user or not token.startswith("github_pat_"):
    raise SystemExit("Expected an account and a fine-grained GitHub token")
with tempfile.NamedTemporaryFile(dir=root, mode="w", delete=False) as f:
    json.dump({"github.com": {"user": user, "oauth_token": token}}, f)
os.replace(f.name, root / "hosts.yml")
PYTHON
```

In a fresh agent session, run `gh repo view OWNER/REPO` and
`git ls-remote git@github.com:OWNER/REPO.git HEAD` separately on a selected
private repository. Verify a private repository outside the grant is denied.
Revoke the old token after checking the new one. Avoid `gh auth login` and
`gh auth switch` in agent sessions. Use the same procedure to rotate.

## Forgejo

1. Open [Forgejo applications](https://git.lab.vartiainen.io/user/settings/applications)
   in your browser. Check the existing agent token's repository selection and
   scopes if shown. A 404 from `fj` and 403 from Git on a known private repo
   can indicate a missing grant. Check the account's own access too.
2. Choose **Generate new token** and give it a distinct name. Under
   **Specific repositories**, select **every repository owned by ville**,
   including private and archived repositories. Check the full owner list
   against these examples.

   - `ville/homelab`, `ville/nix-config`, `ville/agent-server`
   - `ville/agent-hub`, `ville/agent-secret-proxy`, `ville/agent-sandbox`
   - `ville/agent-skills`, `ville/platform-ui`, `ville/e2e-temporal-smoke`

   Repeat the selection when adding a repository. **All** also covers unrelated
   repositories the account can access. For automatic coverage, use it only
   with a dedicated account whose access is limited to the intended repositories.

3. Grant `write:repository` and `write:issue`, which include read access, and
   no other scope. See [Forgejo access token scopes](https://forgejo.org/docs/latest/user/authentication/token-scope/).
   Keep your personal login in its normal home.
4. Generate the token yourself. In a regular Mac terminal, run the following
   command and enter it on stdin. Keep it out of command arguments, chat and
   project files.

   ```sh
   HOME=~/.local/share/agent-forge fj auth add-token --host https://git.lab.vartiainen.io
   ```

5. In fresh Claude Code, Codex, Pi and OpenCode sessions, run each command separately.
   Expect repository metadata, an issue list (possibly empty) and a HEAD
   reference for a nonempty repository. Repeat for each selected repository,
   including one that worked before the rotation.

   ```sh
   fj repo view git.lab.vartiainen.io/ville/agent-server
   fj issue search -r git.lab.vartiainen.io/ville/agent-server
   git ls-remote https://git.lab.vartiainen.io/ville/agent-server.git HEAD
   ```

6. To check write access, ask an agent to push a throwaway branch and delete
   it again. Each push should prompt.
7. Revoke the old agent token in Forgejo after verification. To revoke access
   later, remove the replacement agent token there too.

For a separate gateway check, call `forgejo__repo_read` with method `get`,
owner `ville` and the repository name. Listing the authenticated user's
repositories needs `read:user`. Named checks avoid that extra scope.
