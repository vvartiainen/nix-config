{
  pkgs,
  config,
  lib,
  ...
}:
let
  cargoBin = "${config.home.homeDirectory}/.cargo/bin";
  mergeConfig = import ../../../lib/merge-config.nix { inherit lib pkgs config; };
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

    sessionPath = [ cargoBin ];

    activation.cargoCredentialProviders = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
      lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
        name = "cargo-config";
        path = "${config.home.homeDirectory}/.cargo/config.toml";
        format = "toml";
        # Cargo tries the last provider first: appending could put plaintext ahead of Keychain.
        settings.registry.global-credential-providers = [
          "cargo:token"
          "cargo:macos-keychain"
        ];
      })
    );
  };
}
