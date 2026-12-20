# The flake inputs that a bare `just up` updates: all of them except the
# private Forgejo inputs that the host data leaves off, which a Mac without
# Forgejo access cannot fetch. Reads the host directory from HOST_DIR, so it
# needs `nix eval --impure`.
let
  host = import (/. + builtins.getEnv "HOST_DIR");
  enabled = {
    agent-hub = host.agentHub or false;
  };
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  names = builtins.attrNames lock.nodes.${lock.root}.inputs;
in
builtins.concatStringsSep " " (builtins.filter (name: enabled.${name} or true) names)
