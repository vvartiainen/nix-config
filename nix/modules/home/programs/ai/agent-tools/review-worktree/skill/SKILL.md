---
name: review-worktree
description: Open the current task's local Git checkout for the user to review in a new Kitty window and hand off validation instructions.
disable-model-invocation: true
---

Use when the user asks to open or hand off changes for review. Identify the
task's exact local checkout root and the commit it started from. Use the task
checkout even if the project root is a different checkout. Invoke:

```sh
agents-review-worktree "/absolute/path/to/worktree" --base BASE_COMMIT
```

Omit `--base` when the task base is unknown. Follow the client’s normal
permission flow for opening Kitty. If Kitty is unavailable or the client
cannot reach it, give the user the command for their Mac.

State the checkout and base, summarize the changes, what was verified and the steps the user can run after
review. Include expected outcomes where known. Opening the review only shows
changes. Leave the choice to open a shell or run a verification command to
the user.
