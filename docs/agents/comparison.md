# Agent comparison

What each agent client may do and which one to pick. Paths, secrets and
diagnostics are in [agent permissions](permissions.md); T3 differences are in
[T3 Code permission modes](permissions.md#t3-code-permission-modes).

In the tables, **runs** means without a prompt, **asks** means you approve
each use, and **denied** means no approval can allow it.

## Which agent to use

| Task | Use | Why |
| --- | --- | --- |
| Everyday work in this or another repository: edit, test, evaluate Nix, commit, read pull requests, web research | Claude Code, in the terminal or T3 | Sandboxed, reaches the Nix daemon, reads `gh`/`fj`, [configured-remote fetches](permissions.md#claudes-fetch-hook) and web research without prompts |
| The same, with downloads from arbitrary hosts | Codex in the terminal | Sandboxed with ordinary internet access |
| T3 work that needs a Codex model | Codex in T3 | Use the [T3 permission mode guidance](permissions.md#t3-code-permission-modes) |
| Code you do not trust, or an untrusted extension or MCP server | Pi | The whole process is confined and no approval can leave the sandbox |
| Nix builds, `tofu apply`, local dev servers | Claude Code or Codex | They can run one approved command outside the sandbox; Pi cannot |
| Copilot models | Copilot | Sandboxed like Claude. Forge views and fetches requiring host credentials may need an approved retry |

## Boundary

| | Claude Code | Codex | Copilot | Pi |
| --- | --- | --- | --- | --- |
| OS sandbox | Each Bash command | Each command | Each command and hook (experimental) | Whole process, with extensions and MCP servers |
| Outside the sandbox | File tools, MCP servers, `gh`, `fj`, `git fetch`, Rex | File tools, MCP servers, allowed `gh`/`fj` views | File tools, MCP servers | SSH agent |
| Mode | Accept edits | On request, reviewed by you | Allow and deny flags from the `copilot` shell function | Permission extension, YOLO off |
| Approved run outside the sandbox | Yes | Yes | Yes | Never |
| Start it | `claude` | `codex`, through the zsh wrapper in linked worktrees | `copilot` from zsh; other shells skip the flags | `pi` from the project root |

## Files

| | Claude Code | Codex | Copilot | Pi |
| --- | --- | --- | --- | --- |
| Workspace writes | Runs | Runs | Runs | Runs |
| Writes elsewhere | Scratch and agent caches; rest asks | Scratch, agent caches, its worktrees; rest asks | Scratch and agent caches; rest asks | Scratch, agent caches, Pi state; rest fails |
| Reads outside the workspace | Sibling projects, tool paths and system paths; rest of home asks | Sibling projects and tool paths; rest of the disk asks | Tool paths; rest asks | Tool paths; rest fails |
| Credential paths and `.env`, `*.pem`, `*.key` | Denied for commands and the Read tool | Denied | Denied | Denied |
| `.git/hooks`, `.git/config` | Read-only | Read-only | Read-only | Read-only |

## Network

| | Claude Code | Codex | Copilot | Pi |
| --- | --- | --- | --- | --- |
| Commands | Shared package/source hosts; other hosts ask | Any host | Shared package/source hosts | Any host |
| Services on this Mac | Asks | Blocked | Blocked | Blocked |
| Unix sockets | Nix daemon and the OpenTofu plugin directory | Nix daemon and the OpenTofu plugin directory | Nix daemon, OpenTofu plugin directory and Herdr | Injected SSH agent and system DNS |
| Web tools | Search and fetch run | Live web search | Documentation domains run | Search and fetch run |

The [shared host list](permissions.md#network) allows every request to its
hosts, not only downloads.

## Commands

| | Claude Code | Codex | Copilot | Pi |
| --- | --- | --- | --- | --- |
| Inspection: `git status`, `git diff`, `ls`, `cat` | Runs | Runs | Runs | Runs |
| `nix eval`, `nix flake show` | Runs | Runs | Runs | Fails |
| Tests, builds, `git add`, `git commit`, `rm`, `just` | Runs | Runs | Listed runners and `just lint` run; the rest asks | Runs |
| Nix build, run, develop and store | Asks | Asks | Asks | Fails |
| `nix fmt`, `npm ci`, `pnpm install`, `uv sync` | Runs in sandbox | Runs in sandbox | Runs in sandbox | Runs in sandbox; Nix daemon unavailable |
| Host installs, publishing, `sudo`, `ssh`, `open`, `tofu apply` | Asks | Asks | Asks | Asks; SSH works through the agent, other host services fail |
| Direct `git push` | Denied | Denied | Denied | Denied |
| Forge writes | Asks | Asks | Asks | Asks |
| `git fetch` | [Configured remotes run](permissions.md#claudes-fetch-hook); other forms ask | Sandboxed; host retry asks | Sandboxed; host retry asks | Sandboxed |
| `gh` and `fj` read-only views | Runs | Runs | Approved retry | `fj` runs with the forge token; `gh` fails |
| Rex, Kitty, Incus | Rex always asks; others ask beyond help and listings | Always asks | Asks beyond help and listings | Asks, then fails |
| `op read`, keychain lookups, `git reset --hard`, `git clean -f`, disk erase | Denied | Denied, exact prefixes only | Denied, exact prefixes only | Denied |
| Catalog MCP tools | Runs | Client prompt | Runs | Asks |

Where a client matches exact prefixes only, a reordered form such as
`git reset HEAD~1 --hard` is not denied: it runs in the sandbox or asks.
