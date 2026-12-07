{
  description = "vvartiainen nix-config";

  inputs = {
    # Return to nixpkgs-unstable once Home Manager master moves to 27.05.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # Keep the Rosetta VM image independent of desktop package updates.
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Use the upstream package and dependency pins for the experimental editor.
    neovim-nightly.url = "github:nix-community/neovim-nightly-overlay";

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    cli-toolbox = {
      url = "github:vvartiainen/cli-toolbox";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Agent Hub's agentctl comes from Nix so that agents run the store copy,
    # which they cannot modify and which its user-step runner accepts. It
    # tracks the local checkout rather than the forge because Nix fetches run
    # in the agent sandbox, which cannot use the SSH key, so agents could not
    # update the lock. The trade-off: another host cannot build this lock
    # without its own checkout at the same path.
    agent-hub = {
      url = "git+file:///Users/villevartiainen/prog/agent-hub?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Track the preview channel; Nix locks the immutable release URL that it
    # redirects to, so `nix flake update rex` moves to the newest preview.
    # The CLI and the GUI build in nix/modules/darwin/programs/rex.nix share an
    # API revision, so bump that app pin together with this input.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };

    # Builds the spiced Spotify app bundle; it patches the nixpkgs package.
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # On-demand Lima/Rosetta Linux builder; update its VM image separately.
    nix-rosetta-builder = {
      url = "github:cpick/nix-rosetta-builder";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    # asmvik/yabai fork with macOS 27.0-27.2 support. Pinned to a release tag:
    # the scripting addition from this source is injected into Dock as root.
    yabai-src = {
      url = "github:Christian-SC26/yabai/v7.4.0";
      flake = false;
    };

    # Per-machine identity, kept out of this repo; see nix/host-unset.
    # TODO: Should probably be required in some default location instead of override in justfile?
    host = {
      url = "path:./nix/host-unset";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      nix-darwin,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      host = import inputs.host;

      inherit (host)
        userName
        hostName
        repoRoot
        ;

      # The model and effort table for the agent instructions, as plain
      # Markdown from the host. Old host files without it fail with a
      # message pointing at docs/agents/config.md.
      agentModelsMarkdown = host.agentModelsMarkdown or null;

      # Agent Hub installs only where the host opts in: its input is a local
      # checkout that other Macs lack, and Nix fetches an input only when a
      # module uses it.
      agentHub = host.agentHub or false;

      # Nested virtualization needs an M3 or newer and macOS 15+.
      hardware = {
        inherit (host) nestedVirtualization;
      };
    in
    {
      packages.aarch64-darwin = {
        validate-agent-config =
          (import ./nix/validation/agent-config-validation.nix {
            pkgs = nixpkgs.legacyPackages.aarch64-darwin;
          }).validator;
        test-repository = import ./nix/validation/repository-tests.nix {
          pkgs = nixpkgs.legacyPackages.aarch64-darwin;
          darwin = self.darwinConfigurations.${hostName};
        };
        check-repository = import ./nix/validation/repository-checks.nix {
          pkgs = nixpkgs.legacyPackages.aarch64-darwin;
        };
      };

      # Linux too, for `nix develop` in agent workspaces; the checks and the
      # fast tests need no Darwin system.
      devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ] (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          checker = import ./nix/validation/repository-checks.nix { inherit pkgs; };
        in
        {
          default = pkgs.mkShellNoCC {
            # The checker's bare python3 would otherwise shadow the one with libraries.
            packages = [
              (import ./nix/validation/python.nix { inherit pkgs; })
              # The validation recipes in AGENTS.md run through just.
              pkgs.just
            ]
            ++ pkgs.lib.remove pkgs.python3 checker.tools;
            # Kitty sources for Pyright (see pyrightconfig.json); the Homebrew app
            # only ships compiled modules.
            shellHook = ''
              mkdir -p .direnv
              ln -sfn ${pkgs.kitty.src} .direnv/kitty-src
              # Scan staged changes for secrets. Set only when unset; a sandbox
              # with a read-only .git/config just keeps the hook off.
              if _hooks_root=$(git rev-parse --show-toplevel 2>/dev/null) &&
                [ -d "$_hooks_root/nix/git-hooks" ] &&
                ! git config --get core.hooksPath >/dev/null 2>&1; then
                git config core.hooksPath nix/git-hooks 2>/dev/null || true
              fi
              unset _hooks_root
            '';
          };
        }
      );

      darwinConfigurations.${hostName} = nix-darwin.lib.darwinSystem {
        modules = [
          home-manager.darwinModules.home-manager
          ./nix/hosts/mbp
          # Private modules from the host data, e.g. work-only config.
          { home-manager.sharedModules = host.homeModules or [ ]; }
        ]
        ++ host.darwinModules or [ ];

        specialArgs = {
          inherit
            inputs
            self
            hardware
            userName
            hostName
            repoRoot
            agentModelsMarkdown
            agentHub
            ;
        };
      };
    };
}
