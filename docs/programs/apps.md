# Smaller apps

These work after a switch, apart from the steps below. Update traps and fixes
are in the knowledge base under
[Mac apps](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/mac-apps.md).

| App              | What to know                                                                                                                                                                   |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Amphetamine      | Quit and reopen it after the first switch, then turn off **Allow system sleep when display is closed**. Do not run the Power Protect installer.                                |
| direnv           | Put `use flake` in `.envrc` and run `direnv allow` to load a project's dev shell.                                                                                              |
| Docker and Cargo | New registry logins go to the Keychain. [Move old plaintext logins](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/registry-credentials.md) by hand. |
| IINA             | Right-click a page in Zen to open it in IINA. Cast with **Plugins → AirPlay → Cast to TV**.                                                                                    |
| SF Symbols       | Update the version and hash together in [sf-symbols.nix](../../nix/modules/darwin/programs/sf-symbols.nix).                                                                    |
| Spotify          | Themed by [spotify.nix](../../nix/modules/darwin/programs/spotify.nix). Do not add it to Homebrew. If it opens unthemed, quit it and apply again.                              |
| Xcode            | No simulators are created by default. Choose **Manage Devices…** in Xcode's run destination menu, then **Add Device (+)**.                                                     |
| Zen              | Quit it before a switch, or its shortcuts and link routing are not updated. See the [shortcuts](../keybindings.md#zen).                                                        |
