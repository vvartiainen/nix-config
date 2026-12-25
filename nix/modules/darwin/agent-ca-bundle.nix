# System CA bundle without TRUSTED CERTIFICATE duplicates, which macOS curl refuses.
# nixpkgs' ca-no-trust-rules bundle lacks security.pki certs and keeps removed roots.
{ config, pkgs, ... }:
{
  environment.etc."ssl/certs/agent-ca-bundle.crt".source =
    pkgs.runCommand "agent-ca-bundle.crt" { }
      ''
        awk '/^-----BEGIN CERTIFICATE-----/ { keep = 1 }
             keep
             /^-----END CERTIFICATE-----/ { keep = 0 }' \
          ${config.environment.etc."ssl/certs/ca-certificates.crt".source} > "$out"
        grep -q 'BEGIN CERTIFICATE' "$out"
      '';
}
