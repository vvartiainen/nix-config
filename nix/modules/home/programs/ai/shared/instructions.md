# Global instructions

- Never add trailers to Git commit messages or pull request descriptions.
- Keep secrets out of command arguments, logs, and version control.
- Finish Git work with a local commit and report the branch and commit ID.
  Leave pushes and pull request creation to the user.

## Workstation tools and permissions

- Follow the active session policy and repository instructions. For sandbox
  errors, approval rules, forge commands, and Kitty or Rex socket selection,
  read `docs/agents/permissions.md` in the nix-config checkout at
  `~/prog/nix-config`. Use the workspace copy when working in nix-config.
  See `docs/agents/comparison.md` for differences between clients.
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
