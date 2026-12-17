# Where the guest finds its credential proxy and what it tells agents about
# itself. The defaults describe the VM on the Mac; a WSL guest on a PC sets
# them in the host file's `agentVmModules` (docs/agents/agent-vm-wsl.md).
{ config, lib, ... }:
{
  options.agentVm = {
    wsl = lib.mkEnableOption "the instructions for a WSL 2 guest on a Windows PC";

    proxy = {
      host = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "Address of the credential proxy. The Mac's arrives on the guest's loopback through a tunnel.";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 3128;
        description = "Port of the credential proxy.";
      };
      client = lib.mkOption {
        type = lib.types.str;
        default = "agent-vm";
        description = "The guest's client name in the credential proxy.";
      };
    };

    instructions = lib.mkOption {
      type = lib.types.lines;
      default = builtins.readFile (
        if config.agentVm.wsl then ./instructions-wsl.md else ./instructions.md
      );
      defaultText = lib.literalExpression "builtins.readFile ./instructions.md";
      description = "The environment section of the agents' instructions.";
    };
  };
}
