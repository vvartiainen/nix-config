{
  description = "vvartiainen nix-config";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    # Keep the Rosetta VM image independent of desktop package updates.
    nixpkgs-stable.url = "github:NixOS/nixpkgs/nixos-26.05";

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

    # Private Forgejo inputs, fetched over SSH. Nix fetches a locked input only
    # when evaluation uses it, so only hosts whose data sets `agentHub` or
    # `agentVm` need access. See docs/design/host-data.md.
    agent-hub = {
      url = "git+ssh://git@git.lab.vartiainen.io:2222/ville/agent-hub.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agent-secret-proxy = {
      url = "git+ssh://git@git.lab.vartiainen.io:2222/ville/agent-secret-proxy.git";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The ville-skills marketplace for the agent VM.
    agent-skills = {
      url = "git+ssh://git@git.lab.vartiainen.io:2222/ville/agent-skills.git?ref=main";
      flake = false;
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

    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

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

      agentModelsMarkdown = host.agentModelsMarkdown or null;

      agentHub = host.agentHub or false;
      agentVm = host.agentVm or false;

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
              pkgs.just
            ]
            ++ pkgs.lib.remove pkgs.python3 checker.tools;
            # Kitty sources for Pyright (see pyrightconfig.json); the Homebrew app
            # only ships compiled modules.
            shellHook = ''
              export NIX_CONFIG_DEV_ROOT="$(pwd -P)"
              mkdir -p .direnv
              ln -sfn ${pkgs.kitty.src} .direnv/kitty-src
            '';
          };
        }
      );

      # The dotfile links point into the flake source, so the VM needs no
      # checkout of this repository.
      homeConfigurations = nixpkgs.lib.optionalAttrs agentVm {
        agent-vm = home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            system = "aarch64-linux";
            config.allowUnfree = true;
          };
          modules = [ ./nix/hosts/agent-vm ] ++ host.agentVmModules or [ ];
          extraSpecialArgs = {
            inherit inputs;
            repoRoot = self.outPath;
          };
        };
      };

      darwinConfigurations.${hostName} = nix-darwin.lib.darwinSystem {
        modules = [
          home-manager.darwinModules.home-manager
          ./nix/hosts/mbp
          ./nix/modules/darwin/ssh-known-hosts.nix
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
            agentVm
            ;
        };
      };
    };
}
