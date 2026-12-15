# Docker registry credentials

On macOS, Nix installs `docker-credential-osxkeychain` and sets
`credsStore` to `osxkeychain` in `~/.docker/config.json`. Docker continues
to manage the file. Registry-specific `credHelpers` take precedence.
See [Docker login](https://docs.docker.com/reference/cli/docker/login/)
and [Linux builders](linux-builders.md#docker-and-podman).

## Existing logins

Switching the default helper does not migrate credentials. Before switching,
make sure you can sign in again. For each registry using the old default
store, run `docker logout registry.example.com` in a regular terminal.
This removes the saved login from the currently selected store. Leave
registries with their own helpers alone.

After switching, run `docker login registry.example.com` and verify access
to a private image. Use `docker login` without a hostname for Docker Hub.
If you already switched, sign in again and check for leftover inline
credentials. This command prints only registry names and ignores empty
entries that Docker keeps even when Keychain holds the credential.

```sh
jq -r '.auths // {} | to_entries[]
  | select(.value.auth or .value.identitytoken or .value.registrytoken)
  | .key' ~/.docker/config.json
```

Revoke any obsolete tokens at the registry. A previous helper may still
hold a copy if you switched before logging out.
