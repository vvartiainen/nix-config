{
  pkgs,
  config,
  lib,
  ...
}:
let
  cargoBin = "${config.home.homeDirectory}/.cargo/bin";
  mergeConfig = import ../merge-config.nix { inherit lib pkgs config; };
in
{
  home = {
    packages = with pkgs; [
      rustc
      cargo
      rustfmt
      clippy
      rust-analyzer
    ];

    # cargo install still drops binaries here.
    sessionPath = [ cargoBin ];

    # Linux hosts (the agent VM) have no keychain. Keep Cargo's default there.
    activation.cargoCredentialProviders = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
      lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "cargo-config";
        path = "${config.home.homeDirectory}/.cargo/config.toml";
        format = "toml";
        # Cargo tries the last provider first. Appending missing providers
        # could put plaintext storage ahead of an existing Keychain entry.
        settings.registry.global-credential-providers = [
          "cargo:token"
          "cargo:macos-keychain"
        ];
      })
    );
  };
}
