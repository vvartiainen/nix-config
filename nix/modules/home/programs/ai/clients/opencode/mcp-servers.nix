# Every server of programs.mcp.servers in OpenCode 2's form, for the Mac and
# the agent VM.
{ lib, config }:
lib.mapAttrs (
  _: server:
  let
    s = lib.hm.mcp.transformMcpServer { inherit server; };
  in
  lib.optionalAttrs ((s.enabled or true) == false) { disabled = true; }
  // (
    if s ? url then
      {
        type = "remote";
        inherit (s) url;
      }
      // lib.optionalAttrs (s ? headers) { inherit (s) headers; }
    else
      {
        type = "local";
        command = [ s.command ] ++ s.args or [ ];
      }
      // lib.optionalAttrs (s ? env) { environment = s.env; }
  )
) config.programs.mcp.servers
