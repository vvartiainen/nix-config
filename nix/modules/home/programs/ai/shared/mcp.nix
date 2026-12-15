{
  config,
  lib,
  pkgs,
  ...
}:
let
  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };
  typedMcpServers = lib.mapAttrs (
    _: server:
    lib.hm.mcp.transformMcpServer {
      inherit server;
      extraTransforms = [ lib.hm.mcp.addType ];
    }
  ) config.programs.mcp.servers;
in
{
  imports = [ ./mcp-servers.nix ];

  options.agentMcp = {
    gatewaySockets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Agent Hub socket granted to sandboxed MCP clients.";
    };

    piHookSocket = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Agent Hub socket that runs `agentctl hook pi` for Pi's sandboxed extension.";
    };

    # For servers in Claude Code's own format that the other clients cannot
    # read, such as one that takes its headers from a `headersHelper`.
    claudeOnlyServers = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = { };
      description = "MCP servers for Claude Code only, written as Claude Code expects them.";
    };
    codexOnlyServers = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      default = { };
      description = "MCP servers for Codex only, written as Codex expects them.";
    };

  };

  config = {
    programs.mcp.servers.nixos.command = lib.getExe pkgs.mcp-nixos;
    home.packages = [ pkgs.mcp-nixos ];

    # Claude and Pi update their own MCP files. Restore the declared servers
    # after the workstation's global cleanup and Claude state migration.
    home.activation.developerMcp = lib.hm.dag.entryAfter [ "linkGeneration" ] (
      mergeConfig {
        name = "claude-code-mcp";
        path = "${config.programs.claude-code.configDir}/.claude.json";
        settings.mcpServers = typedMcpServers // config.agentMcp.claudeOnlyServers;
      }
      + mergeConfig {
        name = "pi-mcp";
        path = "${config.programs.pi-coding-agent.configDir}/mcp.json";
        settings.mcpServers = typedMcpServers;
      }
    );
  };
}
