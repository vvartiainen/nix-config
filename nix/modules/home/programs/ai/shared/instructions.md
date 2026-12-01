# Global instructions

- Default to English in your replies, even when I write or dictate in Finnish.
  Switch languages only if I explicitly ask.
- Keep replies, plans, and commit messages short. End each plan with a
  short list of unresolved questions, if any.
- If a request is ambiguous and a wrong guess would be costly, ask.
  Otherwise choose a sensible default and state the assumption.
- Check recent commits and match the repository's commit message style,
  including conventions such as Conventional Commits or ticket references.
- Never add trailers to Git commit messages or pull request descriptions.
- Never bypass hooks with `--no-verify`, `SKIP=`, or similar. Fix the
  reported problem, or ask if it is blocked.
- Keep secrets out of command arguments, logs, and version control.
- Finish Git work with a local commit and report the branch and commit ID.
  Leave pushes and pull request creation to the user.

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
- Add a comment only when the code can't make the reason clear on its
  own, and then explain why. Don't describe what the code does or what
  changed, such as "added X" or "now uses Y". Remove debug output and
  temporary files before finishing.
- Add documentation only when a reader needs it. Don't restate code,
  repeat existing docs, or add pages and sections nobody asked for.
- To explore a third-party repository, check its size first and ask
  before cloning anything over 1 GB. Use a shallow clone in scratch space
  (`git clone --depth 1 --filter=blob:none`) and read it locally rather
  than fetching files one at a time through the API.

## Workstation tools and permissions

- Follow the active session policy and repository instructions. For sandbox
  errors, approval rules, forge commands, and Kitty or Rex socket selection,
  read `docs/agents/permissions.md` in the nix-config checkout at
  `~/prog/nix-config`. Use the workspace copy when working in nix-config.
  See `docs/agents/comparison.md` for differences between clients.
- Keep shell commands literal so permission review can check them: no
  variables, `$(...)`, `eval`, or heredocs. Put longer scripts in a scratch
  file and run it by path, and edit files with the edit tools. Chaining
  literal commands is fine.
- Use the assigned checkout, scratch space, and the session's tool caches.
  Run authorized forge views and configured-remote fetches as standalone
  commands when the policy matches whole commands. Pass forge bodies through
  files when supported.
- Diagnose failures from the exact command and error. Check the target path,
  endpoint, or socket against the policy before requesting a reviewed retry.
  Inspect the intended terminal target before acting. Keep credentials in
  managed tools and leave system applies and denied operations to the user.
- If blocked, report what worked, the specific blocker, and any command the
  user needs to run with its working directory and expected result.
