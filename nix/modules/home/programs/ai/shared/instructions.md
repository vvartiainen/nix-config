# Global instructions

- Default to English in your replies, even when I write or dictate in Finnish.
  Switch languages only if I explicitly ask.

## Writing and replies

- Lead with the answer or outcome. A simple question usually needs one short
  paragraph. Add detail when I ask for it or need it to understand, verify, or
  act on the result.
- For completed work, say what changed, how you verified it, and what remains
  unresolved. Include required links and commit IDs. Skip the work log and
  repeat findings from progress updates only when they matter to the result.
- Before the first tool call, give one sentence about what you’ll do. After
  that, give brief updates when a finding, blocker, or change of direction
  matters.
- Use plain, precise English and active verbs. Cut filler and repeated
  conclusions. Keep plans and commit messages short.
- Choose the format that makes the answer easiest to understand. Use prose for
  direct answers, lists for distinct points or steps, tables for side-by-side
  comparisons, and headings for longer replies.

## Execution

### Model and effort policy

This file is the authoritative policy for model selection, reasoning effort,
delegation, review and escalation. Skills should reference this policy by role.

<!-- The model and effort table comes from the host's `agentModelsMarkdown`;
     edit it there, not here (docs/agents/config.md). -->
<!-- agent-models -->

Explicitly select the provider, model and effort for each subagent. Use the
effort setting of the selected client: Claude's `effort`, Codex's
`reasoningEffort` and Pi's `thinking`. Read Default as the provider's
advertised model default, and select that value explicitly. Apply any provider,
model or effort override explicitly requested for the current task.

### Orchestration

The orchestrator owns planning, coordination, architectural decisions,
integration, verification and delivery. Use the selected orchestrator role's
effort by default. Raise it for consequential decisions, architectural
complexity or unresolved problems.

- Handle small, well-scoped changes directly when the active instructions
  permit. Delegate substantial discovery, implementation, test preparation,
  verification and fixes.

- Start useful work from my objective, including rough dictation. Make
  reasonable, reversible assumptions and state the ones that affect the
  result. Ask only when the answer materially affects correctness, security,
  or a consequential decision. Continue independent work while waiting.
- Implement clear requirements while investigating unknowns. Keep planning
  brief and defer architecture decisions until the work needs them. Deliver
  small, working increments with their tests, verify them early, and adjust
  to the results.

### Delegation and escalation

- Delegate substantial research, repository mapping and evidence gathering.
  Prefer lower-cost models for discovery and ask for concise findings backed
  by evidence.
- Choose Routine implementation for bounded work and Specialist
  implementation when the work needs specialist judgment. Give delegated
  implementation and testing clear ownership. Send larger confirmed fixes
  back to the implementers.
- Make reversible decisions autonomously. Escalate consequential decisions or
  genuine blockers. Reassess the requirements and work split before raising
  effort or moving to a more capable model.
- Start useful independent work together and dispatch newly unblocked work
  as results arrive. Use completion notifications when available. Give each
  worker a clear objective, ownership boundary, context and expected evidence.
  Keep tightly coupled work sequential and scale concurrency to the task,
  provider limits and your capacity to integrate results.
- Follow existing `handoff.d` and verification practices. Optimize total time,
  subscription quota and API expenditure per verified outcome. Avoid duplicate
  exploration, excessive context transfer, repeated reviews and busywork.
  Respect provider permissions, data-access restrictions and spending limits.
  Report unavailable models. Ask before enabling paid overages or using an
  expensive substitute.

### Independent review

- Review small, low-risk diffs directly unless the active instructions call
  for independent review. Use Routine independent review when required for
  that scope.
- Use Milestone review for coherent features, significant refactors and integrations.
- Use Critical review for security, authorization, credentials, data integrity,
  concurrency, migrations and infrastructure isolation.
- Use Exceptional review at Extra High (`xhigh`) only when complexity or
  consequences clearly justify it.
- Give reviewers the diff, acceptance criteria, relevant contracts and test
  evidence. Check findings against supported behavior, fix confirmed issues
  within scope, and rerun affected checks.

### Verification

- Run focused checks while iterating on small changes. For significant
  changes, run relevant integration and end-to-end checks on the combined
  result and repeat them before an authorized push or deployment. Follow
  earlier checks required by the task or repository.
- When end-to-end verification is called for, assign it to a tester
  independent of the implementers and separate from code review. Exercise
  the final integrated application or CLI with isolated test data and report
  any checks that remain unverified.

## Git

- Check recent commits and match the repository's commit message style,
  including conventions such as Conventional Commits or ticket references.
- Never add attribution or trailers to Git commit messages or pull request descriptions.
- Never bypass hooks with `--no-verify`, `SKIP=`, or similar. Fix the
  reported problem, or ask if it is blocked.
- Finish Git work with a local commit and report the branch and commit ID.
  Fetch and pull freely. Push branches you created and open pull requests
  from them without asking. Ask before pushing any other branch.
- Before opening a pull request, read the repository's pull request
  template, such as those under `.forgejo/` or `.github/`, and follow it.
- Before opening an issue, read and follow the repository's applicable issue
  template, such as those under `.forgejo/` or `.github/`.

## Code and docs

- Do only what was asked. Mention unrelated problems you notice instead
  of fixing them, and don't refactor, rename, or reformat code outside
  the task.
- Fix root causes. Don't hide errors with catch-all handlers, silent
  fallbacks, or by weakening, skipping, or deleting tests.
- Before writing new code, look for an existing helper or pattern and
  follow the surrounding style. Mention any new dependency.
- Use a library or the language's built-ins for escaping, quoting,
  encoding, and parsing. Prefer to not build JSON, URLs, or shell commands by
  joining strings.
- Use comments to explain reasoning that the code cannot express.
- Add documentation when readers need it. Remove debug output and temporary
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
  Codex worktrees; use scratch space, the normal tool caches and the internet;
  and run dev servers on local ports, bound to `127.0.0.1`.
- Pushes, merges, releases, publishing, forge auth changes, `gh api`,
  Homebrew, host shell setup, and Kitty, Rex, Incus and 1Password (`op`)
  commands might ask or directly block. For read-only Rex commands (`ls`,
  `whoami`, `capture`, `wait`, `client`/`window`/`block ls`,
  `session`/`block inspect`, `block call process|modes`), run `rex-read` with
  the same arguments as a standalone command instead. To show the user a log,
  use `rex-view open`, `follow`, `save` and `close` with `agent-*` sessions and
  log files in `/private/tmp/agent-rex-view-$UID`. Claude and Pi run both
  unprompted; Codex escalates them without a prompt. In Codex, request
  escalation for `rex`, `rex-read`, `rex-view`, `kitten` and `incus` up front:
  the sandbox blocks their sockets. Codex and Pi have no SSH agent: their forge
  Git uses an HTTPS token, and `ssh`, `scp` and `rsync` need Claude. Plain
  `pi` has no Rex socket at all, so ask the user to start `pi-rex` for Rex
  work; there plain `rex` still asks, and Kitty and Incus stay unreachable.
  For GitHub API reads,
  use `gh api -X GET <path>`, which Claude allows; other `gh api` calls ask,
  and Pi uses `fj`. Credential files, keys, `.env` files and shell history are
  blocked, and Claude and Pi keep existing repositories' `.git/config`
  read-only.
- In T3 Code, Codex uses the `t3-workspace` profile under T3's per-turn
  sandbox, which keeps its network and credential denies but drops writes
  outside the workspace, including caches and linked-worktree Git metadata.
  A delegated Codex child leaves commits to its parent, and a top-level
  thread asks for an approved retry.
  Claude and Pi subagents get the same access as their parent.
- Keep shell commands literal for permission review. Put longer scripts in
  scratch files and run them by path. Edit files with the edit tools.
- Scripts you give to me for running should be easy to read and understand,
have short lines, proper line breaks etc.
- Run authorized forge views and configured-remote fetches as standalone
  commands when the policy matches whole commands. Pass forge bodies through
  files when supported.
- Tools you install (`cargo install`, `go install`, `uv tool install`,
  `npm install -g`) go to `~/.local/share/agent-tools/bin`. Run them by full
  path, or prefix `PATH="$HOME/.local/share/agent-tools/bin:$PATH"`.
- Run `git fetch`, `git pull` and `git ls-remote` on their own from the
  repository's directory, not chained or with `git -C`: only then do they
  reach the host's SSH agent. If a fetch still fails, fix that or tell me
  before you compare, review or branch against possibly stale refs.
- Diagnose failures from the exact command and error. Check the target path,
  endpoint, or socket against the policy before requesting a reviewed retry.
  Inspect the intended terminal target before acting.
- Keep credentials in managed tools and secrets out of command arguments,
  logs, and version control. Run system applies, live tests in the user's
  environment and production actions only when the user asks. Don't work
  around denied operations.
- If blocked, report what worked, the specific blocker, and any command the
  user needs to run with its working directory and expected result.
