{ ... }:
{
  imports = [
    ./agent-transcripts.nix
    ../agentsview.nix
    ./docker.nix
    ./jankyborders.nix
    ./onepassword.nix
    ./podman.nix
    ./reloadall.nix
    ./tailscale.nix
  ];
}
