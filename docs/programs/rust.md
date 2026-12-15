# Cargo registry credentials

On macOS, activation sets the global provider order in `~/.cargo/config.toml`.
It preserves other settings, including registry-specific providers, but
rewrites TOML comments and replaces any custom global provider list. If
you have a legacy `~/.cargo/config`, move its settings into `config.toml`
first. Cargo prefers the legacy file when both exist.

```toml
[registry]
global-credential-providers = ["cargo:token", "cargo:macos-keychain"]
```

[Cargo tries the last provider first](https://doc.rust-lang.org/cargo/reference/registry-authentication.html).
New logins use Keychain. Keeping `cargo:token` allows registry token
environment variables and old plaintext entries to work when Keychain
has no matching item. A stored Keychain item can take precedence over an
environment token. The Linux VM keeps its own defaults.

## Migrate existing tokens

Activation leaves stored tokens alone. Work in a regular terminal.

1. Check that nothing overrides the provider for the registry. Look for
   `credential-provider` or `global-credential-providers` in
   `~/.cargo/config.toml` and the project's `.cargo/config.toml`. List the names, not the values, of Cargo
   environment variables:

   ```sh
   env | cut -d= -f1 | grep '^CARGO_REGISTR'
   ```

   A `CREDENTIAL_PROVIDER` or `GLOBAL_CREDENTIAL_PROVIDERS` variable or
   a registry-specific provider sends the login elsewhere. Resolve it first.
2. Run `cargo login` for crates.io or `cargo login --registry <name>` for
   another registry. Enter the token at the prompt.
3. Confirm that Keychain holds the item. Its service is
   `cargo-registry:` followed by the registry's index URL. Search Keychain
   Access for `cargo-registry:`, or run the command below without `-w`
   or `-g`, so it prints the item's attributes and not the token:

   ```sh
   security find-generic-password -s 'cargo-registry:<index-url>'
   ```

   A successful authenticated request does not prove this. While
   `cargo:token` stays in the list, Cargo falls back to the plaintext file.
4. Remove the matching plaintext entry from `~/.cargo/credentials.toml`
   and the legacy `~/.cargo/credentials` if present. Avoid `cargo logout`
   for this cleanup because it can remove the new Keychain entry.
5. Check access again, for example with `cargo owner --list <crate>`.
   Without the plaintext entry, success now comes from Keychain.
