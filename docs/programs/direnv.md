# direnv

direnv with nix-direnv loads a project's flake devShell into the current zsh
when you `cd` into it and unloads it when you leave, instead of starting the
bash subshell of `nix develop`.

## Use a devShell

In a project with a flake that defines a devShell:

```sh
echo "use flake" > .envrc
direnv allow
```

Run `direnv allow` again after editing `.envrc`. The current shell gets
exported variables and PATH from the dev shell.

## Reload

The cache updates when `flake.nix`, `flake.lock` or `.envrc` changes. Force a
reload with `direnv reload`; remove `.direnv/` to drop the cached environment.
