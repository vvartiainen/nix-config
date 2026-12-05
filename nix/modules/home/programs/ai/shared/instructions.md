# Global instructions

- Default to English in your replies, even when I write or dictate in Finnish.
  Switch languages only if I explicitly ask.
- Keep updates, replies, plans, and commit messages short.

## Execution

### Model and effort policy

This file is the authoritative policy for model selection, reasoning effort,
delegation, review and escalation. Skills should reference this policy by role.

| Role | Provider | Model ID | Effort |
| --- | --- | --- | --- |
| Primary orchestrator | Claude | `claude-opus-5-5` | Medium |
| Alternative orchestrator | Codex | `gpt-6.2-sol` | Medium |
| Routine implementation | Pi | `deepseek/deepseek-flash` | Default |
| Specialist implementation | Claude | `claude-sonnet-5-5` | Medium |
| Routine independent review | Codex | `gpt-6.2-sol` | Low |
| Milestone review | Codex | `gpt-6.2-sol` | Medium |
| Critical review | Codex | `gpt-6.2-sol` | High |
| End-to-end testing | Claude | `claude-sonnet-5-5` | Medium |
| Architecture escalation | Claude | `claude-opus-5-5` | High |

Explicitly select the provider, model and effort for each subagent. In T3
Code, use Claude's `effort`, Codex's `reasoningEffort` and Pi's `thinking`.
For DeepSeek, resolve Default to the provider's advertised model default
(currently `thinking=high` in T3 Code) and select it explicitly.

### Orchestration

The orchestrator owns planning, coordination, architectural decisions,
delegation, integration and verification. Delegate all application and test
coding. Run orchestration at Medium by default and reserve High for
consequential decisions, architectural complexity and unresolved problems.

- Start useful work from my objective, including rough dictation. Make
  reasonable, reversible assumptions and state the ones that affect the
  result. Ask only when the answer materially affects correctness, security,
  or a consequential decision. Continue independent work while waiting.
- Implement clear requirements while investigating unknowns. Keep planning
  brief and defer architecture decisions until the work needs them. Deliver
  small, working increments with their tests, verify them early, and adjust
  to the results.

### Delegation and escalation

- Use DeepSeek for repository exploration, bounded implementation, routine
  fixes, mechanical refactoring and unit or integration test implementation.
- Use Sonnet for end-to-end testing at every scope, including focused flows
  and final end-to-end verification.
- Assign specialist work directly to Sonnet when it calls for independent
  engineering judgment. Examples include visual UI implementation and design
  interpretation, complex multi-file changes, difficult debugging and root-cause
  analysis, concurrency, asynchronous behavior, state management, semantic
  merge conflicts, refactors that must preserve behavior and implementation
  of nontrivial independent review findings. Use Medium by default and High
  when the task warrants it.
- Escalate from DeepSeek to Sonnet after two unsuccessful evidence-based
  attempts, or earlier when the task clearly needs a specialist. If Sonnet
  also fails, reassess requirements, decomposition and architecture before
  escalating further. Increase effort or model capability only when justified
  by the problem.
- On substantial tasks, run independent discovery, implementation and testing
  in parallel when the client supports it and parallelism saves time. Give
  each worker a clear scope and distinct files or worktrees for edits.
- Follow existing `handoff.d` and verification practices. Optimize total time,
  subscription quota and API expenditure per verified outcome. Avoid duplicate
  exploration, excessive context transfer, repeated reviews and busywork.
  Respect provider permissions, data-access restrictions and spending limits.
  Report unavailable models. Ask before enabling paid overages or using an
  expensive substitute.

### Independent review

- Use Routine review for small, low-risk changes.
- Use Milestone review for coherent features, significant refactors and integrations.
- Use Critical review for security, authorization, credentials, data integrity,
  concurrency, migrations and infrastructure isolation.
- Use Exceptional review at Extra High (`xhigh`) only when complexity or
  consequences clearly justify it.
- When Codex is the orchestrator, prefer an independent Claude reviewer for
  consequential changes when practical. Use Sonnet and match the effort to
  the review tier.
- Give reviewers the relevant diff, acceptance criteria, contracts, invariants
  and test evidence. Allow investigation of surrounding code needed to assess
  the change. After fixes, review the corrections and affected contracts.
- Run actual end-to-end verification separately from independent review.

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

## Engineering simplicity and proportionality

Prefer the simplest implementation that satisfies the actual requirements and
preserves necessary correctness, reliability and security.

- Prefer existing tools, standard libraries, scripts and established project
  conventions over introducing new languages, dependencies, abstractions or
  infrastructure.
- Do not implement speculative requirements or protect against hypothetical
  scenarios without a credible justification.
- Consider ongoing maintenance burden as part of implementation cost.
- Treat unnecessary complexity as a defect.
- Distinguish realistic failure modes from theoretical edge cases.
- Independent review findings are advisory, not automatic implementation
  requirements.
- The orchestrator must evaluate findings based on likelihood, impact,
  relevance and the complexity introduced by addressing them.
- Fix meaningful defects and regressions. Defer speculative improvements and
  disproportionate defensive engineering.
- When a simpler solution satisfies the same requirements, prefer it.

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
  commands ask. For read-only Rex commands (`ls`, `whoami`, `capture`,
  `wait`, `client`/`window`/`block ls`, `session`/`block inspect`,
  `block call process|modes`), run `rex-read` with the same arguments as a
  standalone command instead. To show the user a log, use `rex-view open`,
  `follow`, `save` and `close` with `agent-*` sessions and log files in
  `/private/tmp/agent-rex-view-$UID`. Claude and Pi run both unprompted; Codex escalates them without a
  prompt. In Codex, request escalation for `rex`, `rex-read`, `rex-view`,
  `kitten` and `incus` up front:
  the sandbox blocks their sockets. Pi grants only the Rex socket, so plain
  `rex` still asks and Kitty and Incus stay unreachable. For GitHub API reads,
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
