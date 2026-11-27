# SF Symbols

Open **SF Symbols** from `/Applications/Nix Apps` or run `sfsymbols --help`.
Nix installs Apple's app and CLI along with the fonts from the same installer.
SF Symbols 27 requires macOS Sonoma (14) or later.
[Apple's requirements](https://developer.apple.com/sf-symbols/)

To update, change the version and hash in
[sf-symbols.nix](../../nix/modules/darwin/programs/sf-symbols.nix). Apple can
replace the disk image at the same URL. Verify the version in the built
app's `Info.plist` before switching.
