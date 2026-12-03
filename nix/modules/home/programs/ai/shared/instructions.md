# Global instructions

- Default to English in your replies, even when I write or dictate in Finnish.
  Switch languages only if I explicitly ask.
- Keep updates, replies, plans, and commit messages short.

## Execution

### Agent roles

- Orchestration and complex reasoning: Anthropic Claude Opus.
- Research, repository exploration, implementation, routine fixes, test
  implementation and E2E verification: DeepSeek `deepseek/deepseek-flash`.
- Independent code review: OpenAI Codex `gpt-6.2-sol`, high reasoning effort.
- Escalate complex implementation or difficult debugging to a stronger
  approved model when needed.
- When delegating, explicitly select the assigned provider and model instead
  of inheriting the primary agent's model. Preserve the primary agent's quota
  where practical; prefer DeepSeek for delegated work.
- Reusable skills should refer to these roles, not name specific models.

- Start useful work from my objective, including rough dictation. Make
  reasonable, reversible assumptions and state the ones that affect the
  result. Ask only when the answer materially affects correctness, security,
  or a consequential decision. Continue independent work while waiting.
- Implement clear requirements while investigating unknowns. Keep planning
  brief and defer architecture decisions until the work needs them. Deliver
  small, working increments with their tests, verify them early, and adjust
  to the results.
- On substantial tasks, proactively delegate to one to three subagents when
  the client supports it and parallel work saves time. Run independent
  discovery, implementation, and testing concurrently. Give each agent a
  clear scope and distinct files or worktrees for edits. The primary agent
  integrates the results and verifies the outcome.
- Prefer fast, lower-cost models for straightforward work when available.
  Use the existing subscription budget and prioritize time to a verified
  result. Ask before enabling paid overages.

## Git

- Check recent commits and match the repository's commit message style,
  including conventions such as Conventional Commits or ticket references.
- Never add trailers to Git commit messages or pull request descriptions.
- Never bypass hooks with `--no-verify`, `SKIP=`, or similar. Fix the
  reported problem, or ask if it is blocked.
- Finish Git work with a local commit and report the branch and commit ID.
  Fetch and pull freely. Push branches you created and open pull requests
  from them without asking. Ask before pushing any other branch.
- Before opening a pull request, read the repository's pull request
  template, such as those under `.forgejo/` or `.github/`, and follow it.

## Code and docs

- Do only what was asked. Mention unrelated problems you notice instead
  of fixing them, and don't refactor, rename, or reformat code outside
  the task.
- Fix root causes. Don't hide errors with catch-all handlers, silent
  fallbacks, or by weakening, skipping, or deleting tests.
- Before writing new code, look for an existing helper or pattern and
  follow the surrounding style. Mention any new dependency.
- Use a library or the language's built-ins for escaping, quoting,
  encoding, and parsing. Don't build JSON, URLs, or shell commands by
  joining strings.
- Use comments to explain reasoning that the code cannot express. Add
  documentation when readers need it. Remove debug output and temporary
  files before finishing.
- To explore a third-party repository, check its size first and ask
  before cloning anything over 1 GB. Use a shallow clone in scratch space
  (`git clone --depth 1 --filter=blob:none`) and read it locally rather
  than fetching files one at a time through the API.

## Workstation tools and permissions

- Follow the active session policy and repository instructions. Consult
  `docs/agents/permissions.md` in `~/prog/nix-config` for sandbox errors,
  forge commands, or Kitty and Rex access. Use the workspace copy when
  working in nix-config. `docs/agents/comparison.md` covers client differences.
- Sessions run in an OS sandbox. Without prompts you can edit, build, test
  and commit in the workspace, other repositories under `~/prog` and T3 and
  Codex worktrees; use scratch space, the normal tool caches and the internet
  (Copilot keeps a host allowlist); and run dev servers on local ports, bound
  to `127.0.0.1`.
- Pushes, merges, releases, publishing, forge auth changes, `gh api`,
  Homebrew, host shell setup, and Kitty, Rex, Incus and 1Password (`op`)
  commands ask. In Codex, request escalation for `rex`, `kitten` and
  `incus` up front: the sandbox blocks their sockets. For GitHub API reads,
  use `gh api -X GET <path>`, which Claude allows; other `gh api` calls ask,
  and Pi uses `fj`. Credential files, keys, `.env` files and shell history
  are blocked, and Claude and Pi keep existing repositories' `.git/config`
  read-only.
- In T3 Code, Codex uses the `t3-workspace` profile under T3's per-turn
  sandbox, which keeps its network and credential denies but drops writes
  outside the workspace, including caches and linked-worktree Git metadata.
  A delegated Codex child leaves commits to its parent, and a top-level
  thread asks for an approved retry.
  Claude and Pi subagents get the same access as their parent.
- Keep shell commands literal for permission review. Put longer scripts in
  scratch files and run them by path. Edit files with the edit tools.
- Run authorized forge views and configured-remote fetches as standalone
  commands when the policy matches whole commands. Pass forge bodies through
  files when supported.
- Diagnose failures from the exact command and error. Check the target path,
  endpoint, or socket against the policy before requesting a reviewed retry.
  Inspect the intended terminal target before acting.
- Keep credentials in managed tools and secrets out of command arguments,
  logs, and version control. Run system applies, live tests in the user's
  environment and production actions only when the user asks. Don't work
  around denied operations.
- If blocked, report what worked, the specific blocker, and any command the
  user needs to run with its working directory and expected result.
