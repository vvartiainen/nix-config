# The flake inputs that a bare `just up` updates: all of them except the
# private Forgejo inputs that the host data leaves off, which a Mac without
# Forgejo access cannot fetch. Reads the host directory from HOST_DIR, so it
# needs `nix eval --impure`.
let
  host = import (/. + builtins.getEnv "HOST_DIR");
  agentHub = host.agentHub or false;
  agentVm = host.agentVm or false;
  enabled = {
    agent-hub = agentHub || agentVm;
    agent-secret-proxy = agentVm;
    agent-skills = agentVm;
  };
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  names = builtins.attrNames lock.nodes.${lock.root}.inputs;
in
builtins.concatStringsSep " " (builtins.filter (name: enabled.${name} or true) names)
