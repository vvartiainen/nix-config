# Private services the agent VM reaches through the credential proxy.
{
  forge = import ../shared/forge/host.nix;
  mcpNixos = "mcp-nixos.lab.vartiainen.io";
  agentHub = "mcp.lab.vartiainen.io";
}
