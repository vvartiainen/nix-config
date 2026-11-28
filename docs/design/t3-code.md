# T3 Code settings

Everyday use is in [agent configuration](../agents/config.md#t3-code-settings).

## Declared values, app-owned state

T3 Code rewrites its settings files while running, so activation merges the
declared values from
[`t3-code.nix`](../../nix/modules/home/programs/ai/clients/t3-code/t3-code.nix) into
them. Activation writes declared settings, drops settings whose declarations
were removed and preserves app-owned values. It updates shortcuts by command
and keeps shortcuts for other commands.

Per-project settings stay app-owned, because T3 keys them by ids from its own
database. Declare environment-wide defaults instead; a per-project override
still wins.

## Pull request merge method

`pullRequestMergeMethod = "rebase"` matches the rebase-only Forgejo
repositories. To merge from your terminal, use `fj pr merge -M rebase`.
