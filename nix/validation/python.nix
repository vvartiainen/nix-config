# Interpreter with the libraries that repository scripts and tests import.
{ pkgs }:
let
  validation = import ./agent-config-validation.nix { inherit pkgs; };
in
pkgs.python3.withPackages (ps: [
  validation
  ps.lz4
  ps.tomli-w
  ps.tomlkit
])
