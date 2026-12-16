# Home configuration for `agent` in the agent VM on the Mac.
{ inputs, pkgs, ... }:
{
  imports = [
    inputs.rex.homeManagerModules.default
    ../../modules/home/base.nix
    ../../modules/home/programs/ai/agent-vm/guest.nix
    ../../modules/home/programs/ai/agent-vm/tailnet.nix
    ../../modules/home/programs/atuin.nix
    ../../modules/home/programs/btop.nix
    ../../modules/home/programs/direnv.nix
    ../../modules/home/programs/forgejo-cli.nix
    ../../modules/home/programs/fzf.nix
    ../../modules/home/programs/git.nix
    ../../modules/home/programs/go.nix
    ../../modules/home/programs/language-tools.nix
    ../../modules/home/programs/lazygit.nix
    ../../modules/home/programs/mise.nix
    ../../modules/home/programs/neovim.nix
    ../../modules/home/programs/rust.nix
    ../../modules/home/programs/starship.nix
    ../../modules/home/programs/yazi.nix
    ../../modules/home/programs/zoxide.nix
    ../../modules/home/programs/zsh.nix
  ];

  home = {
    username = "agent";
    homeDirectory = "/home/agent";
    stateVersion = "26.05";

    # The neovim module installs only `nvim-nightly`.
    packages = [ pkgs.neovim ];
  };

  # Ubuntu's Nix package leaves the user profile off PATH.
  targets.genericLinux.enable = true;

  programs = {
    home-manager.enable = true;
    # Let the Rex module add its terminal-type fallback to the SSH client.
    ssh = {
      enable = true;
      enableDefaultConfig = false;
    };
  };

  # Provisioning enables systemd lingering for agent.
  services.rex.enable = true;
}
