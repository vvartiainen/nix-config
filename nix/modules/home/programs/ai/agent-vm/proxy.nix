# The credential proxy's config for the agent VM, as data. The Mac's module
# renders it to TOML and the tests read it.
let
  lab = import ./lab.nix;
in
{
  # The proxy refuses private upstreams, so each one the guest may use is
  # named here.
  proxy.allow_private = [
    lab.forge.host
    lab.mcpNixos
    lab.agentHub
  ];

  # The forge token is a secret the owner stores in the proxy. A service with
  # inject rules replaces the built-in `forgejo` one, whose `/api/*` rule would
  # also cover the package registry under `/api/packages`. The registry allows
  # anonymous reads, but Forgejo answers 401 to a token without `read:package`
  # instead of treating the request as anonymous. So the token goes only to
  # the REST API (`fj`, forge MCP) and to git smart HTTP.
  services.forgejo = {
    hosts = [ lab.forge.host ];
    inject = [
      {
        paths = [ "/api/v1/*" ];
        action = "header";
        header = "Authorization";
        format = "token %s";
      }
      {
        paths = [
          "*/info/refs"
          "*/git-upload-pack"
          "*/git-receive-pack"
        ];
        action = "basic";
        username = "x-access-token";
      }
    ];
  };

  # The guest's MCP clients, hooks and `agentctl step run` hold a placeholder
  # bearer token. Only the MCP routes receive the agent-vm client's real one.
  services.agent-hub = {
    hosts = [ lab.agentHub ];
    inject = [
      {
        paths = [
          "/mcp"
          "/mcp/*"
        ];
        action = "header";
        header = "Authorization";
        format = "Bearer %s";
      }
    ];
  };
}
