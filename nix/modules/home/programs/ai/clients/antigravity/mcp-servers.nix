# Every server of programs.mcp.servers in Antigravity's mcp_config.json form,
# for the Mac and the agent VM.
# https://antigravity.google/docs/mcp: `command` for stdio servers and
# `serverUrl` for Streamable HTTP; `disabled` keeps a server configured.
{ lib, config }:
lib.mapAttrs (
  _: server:
  lib.hm.mcp.transformMcpServer {
    inherit server;
    exclude = [
      "enabled"
      "type"
      "url"
    ];
  }
  // lib.optionalAttrs ((server.url or null) != null) { serverUrl = server.url; }
  // lib.optionalAttrs (lib.hm.mcp.resolveEnabled server == false) { disabled = true; }
) config.programs.mcp.servers
