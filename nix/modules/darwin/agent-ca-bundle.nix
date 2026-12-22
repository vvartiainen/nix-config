# The system CA bundle without its OpenSSL trust rules, for agent sessions.
#
# ca-certificates.crt lists each root twice, plain and as a TRUSTED
# CERTIFICATE. macOS's /usr/bin/curl refuses the file with "cert already in
# hash table" once SSL_CERT_FILE names it. The plain entries are the roots
# trusted for TLS servers. Filter the system file instead of using nixpkgs'
# ca-no-trust-rules-bundle.crt, which lacks the certificates from
# `security.pki` and still holds the roots nix-darwin removes.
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
