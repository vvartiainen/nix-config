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

    # asmvik/yabai fork with macOS 27 support. Pinned to a reviewed commit: the
    # scripting addition from this source is injected into Dock as root.
    # v7.11.0 plus 0003c8f, which fixes holes in BSP layouts with stacks
    # (Christian-SC26/yabai#30).
    yabai-src = {
      url = "github:Christian-SC26/yabai/0003c8ffa06ff7c2bd52d054a61fe401dbe65a09";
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
      # The Mac's VM is aarch64-linux; the WSL guest on a PC is x86_64-linux.
      agentVmSystem = host.agentVmSystem or "aarch64-linux";

      # The agent VM's home. The tests evaluate it for the Mac, where they can
      # build its generated files.
      agentVmHome =
        {
          system,
          modules ? [ ],
        }:
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
          modules = [ ./nix/hosts/agent-vm ] ++ host.agentVmModules or [ ] ++ modules;
          extraSpecialArgs = {
            inherit inputs agentModelsMarkdown;
            repoRoot = self.outPath;
          };
        };

      # Nested virtualization needs an M3 or newer and macOS 15+.
      hardware = {
        inherit (host) nestedVirtualization;
      };
    in
    {
      packages.aarch64-darwin = {
        convert-claude-hooks = import ./nix/packages/convert-claude-hooks.nix {
          pkgs = nixpkgs.legacyPackages.aarch64-darwin;
        };
        validate-agent-config =
          (import ./nix/validation/agent-config-validation.nix {
            pkgs = nixpkgs.legacyPackages.aarch64-darwin;
          }).validator;
        test-repository = import ./nix/validation/repository-tests.nix {
          pkgs = nixpkgs.legacyPackages.aarch64-darwin;
          darwin = self.darwinConfigurations.${hostName};
          inherit agentVmHome;
        };
      };

      devShells = nixpkgs.lib.genAttrs [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ] (system: {
        default = import ./nix/dev-shell.nix nixpkgs.legacyPackages.${system};
      });

      # The dotfile links point into the flake source, so the VM needs no
      # checkout of this repository.
      homeConfigurations = nixpkgs.lib.optionalAttrs agentVm {
        agent-vm = agentVmHome { system = agentVmSystem; };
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
