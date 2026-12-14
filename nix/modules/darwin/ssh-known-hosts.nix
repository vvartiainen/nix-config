{ inputs, lib, ... }:
let
  file = inputs.host + "/ssh-known-hosts.json";
in
{
  programs.ssh.knownHosts = lib.optionalAttrs (builtins.pathExists file) (lib.importJSON file).hosts;
}
