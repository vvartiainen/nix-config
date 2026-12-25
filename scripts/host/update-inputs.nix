# Inputs for a bare `just up`: skips private ones the host data leaves off.
# Reads HOST_DIR, so it needs `nix eval --impure`.
let
  host = import (/. + builtins.getEnv "HOST_DIR");
  enabled = {
    agent-hub = host.agentHub or false;
  };
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  names = builtins.attrNames lock.nodes.${lock.root}.inputs;
in
builtins.concatStringsSep " " (builtins.filter (name: enabled.${name} or true) names)
