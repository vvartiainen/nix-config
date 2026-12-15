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

Activation leaves stored tokens alone. In a regular terminal, run
`cargo login` for crates.io or `cargo login --registry <name>` for another
registry. Enter the token at the prompt. After verifying access, remove
the matching plaintext entry from `~/.cargo/credentials.toml` and the
legacy `~/.cargo/credentials` if present. Avoid `cargo logout` for this
cleanup because it can remove the new Keychain entry.
