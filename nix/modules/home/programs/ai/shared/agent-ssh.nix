{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.agentSsh;
  forge = import ./forge/default.nix { inherit config lib pkgs; };
  permissions = import ./permissions/default.nix { inherit lib config; };
  marker = permissions.agentSessionMarker;

  # With an agent the public half is enough: ssh asks the agent to sign with
  # the matching key.
  publicKeyFile = pkgs.writeText "agent-ssh-key.pub" "${cfg.publicKey}\n";
in
{
  # Host values come from host data; see docs/runbooks/agent-ssh-key.md.
  options.agentSsh = {
    publicKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA...";
      description = ''
        Public key of the agents' own SSH key in 1Password. Agent sessions
        offer only this key to `hosts`. Null leaves agents on the user's keys.
      '';
    };

    hosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ forge.host ];
      description = "Host names or ssh patterns where agent sessions use the agent key.";
    };
  };

  # The user's ~/.ssh/config is hand-managed and includes this file first, so
  # the agent key comes before any key the user's own blocks add. ssh runs the
  # `exec` test through the user's shell, so it sees the agent session's
  # environment.
  config.home.file.".ssh/agent-identity.conf" = lib.mkIf (cfg.publicKey != null) {
    text = ''
      # Managed by nix-config (agent-ssh.nix). Agent sessions set ${marker.name}.
      Match host ${lib.concatStringsSep "," cfg.hosts} exec "test x${"$"}${marker.name} = x${marker.value}"
        IdentityFile ${publicKeyFile}
        IdentitiesOnly yes
    '';
  };
}
