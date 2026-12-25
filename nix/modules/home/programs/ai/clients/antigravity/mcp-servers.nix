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
