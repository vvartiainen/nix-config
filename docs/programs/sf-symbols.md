# SF Symbols

Open **SF Symbols** from `/Applications/Nix Apps` or run `sfsymbols --help`.
Nix installs Apple's app and CLI along with the fonts from the same installer.
Apple requires macOS 15 or newer for this release.

When migrating from Homebrew, run the usual `just switch` with Homebrew
enabled. Homebrew removes the files recorded by the old cask. If Apple
updated the app in place, an incomplete copy can remain directly in
`/Applications`. Open the copy in **Nix Apps** and use it for Dock shortcuts.

To update, check [Apple's download](https://developer.apple.com/sf-symbols/)
and update the version and hash in
`nix/modules/darwin/programs/sf-symbols.nix`. Apple can replace the disk image
at the same URL. Verify the version in the built app's `Info.plist` before
switching.
