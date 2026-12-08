# T3 Code settings

[Agent configuration](../agents/config.md#t3-code-settings) covers everyday use.

Edit [the Nix module](../../nix/modules/home/programs/ai/clients/t3-code/t3-code.nix)
for environment-wide defaults. Use T3 for per-project settings. Activation
merges declared settings and shortcuts into the files the app also writes.

From a terminal, use `fj pr merge -M rebase` for the rebase-only Forgejo setup.
