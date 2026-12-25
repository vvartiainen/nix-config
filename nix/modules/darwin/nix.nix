_: {
  nix = {
    enable = true;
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
      extra-substituters = [ "https://nix-community.cachix.org" ];
      extra-trusted-public-keys = [
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      download-buffer-size = 256 * 1024 * 1024;
      # Sandbox stays off: on macOS, darwin-rebuild fails with it (Seatbelt profile too large).
      sandbox = false;
      fallback = true;
      connect-timeout = 5;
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
