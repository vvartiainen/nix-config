_: {
  nix = {
    enable = true;
    # Flake inputs replace channels; nix-darwin already pins the nixpkgs
    # registry entry and NIX_PATH to this flake's nixpkgs.
    channel.enable = false;
    settings = {
      trusted-users = [
        "root"
      ];
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      builders-use-substitutes = true;
      # Neovim nightly uses its own nixpkgs, which cache.nixos.org doesn't
      # cover; its overlay publishes builds here.
      extra-substituters = [ "https://nix-community.cachix.org" ];
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      # The 1 MiB default stalls large downloads ("download buffer is full").
      download-buffer-size = 256 * 1024 * 1024;
      # Leave the build sandbox off: on macOS, Nix's Seatbelt profile for the
      # system derivation exceeds the 64 KiB limit ("data object length ...
      # exceeds maximum (65535)"), so darwin-rebuild fails. Agent sandboxes
      # limit what their commands can pass to daemon builds instead.
      sandbox = false;
      fallback = true;
      connect-timeout = 5;
      # Deduplicate each new store path as it is added, instead of a weekly
      # `nix-store --optimise` that scans the whole store and ran for hours
      # on a laptop that sleeps. nix-darwin asserts that the Nix package has
      # the fix for the old macOS store corruption.
      auto-optimise-store = true;
      min-free = 5 * 1024 * 1024 * 1024;
      max-free = 20 * 1024 * 1024 * 1024;
    };

    gc = {
      automatic = true;
      options = "--delete-older-than 1w";
    };
  };

  launchd.daemons = {
    nix-gc.serviceConfig = {
      ProcessType = "Background";
      LowPriorityIO = true;
    };
  };

  nixpkgs.config.allowUnfree = true;
}
