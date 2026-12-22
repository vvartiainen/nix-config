# Shell snippet that merges Nix settings into a config file the app also
# writes, and removes settings dropped from Nix. See merge-config.py.
{
  lib,
  pkgs,
  config,
}:
let
  validation = import ../../validation/agent-config-validation.nix { inherit pkgs; };
in
{
  name,
  path,
  settings,
  format ? "json",
  initial ? { },
  schema ? null,
  mergeStringLists ? [ ],
}:
let
  mergeConfig = pkgs.writers.writePython3Bin "merge-config" {
    # ruff (ruff.toml) sets the line length.
    flakeIgnore = [ "E501" ];
    libraries = [
      pkgs.python3Packages.tomli-w
      validation
    ]
    ++ lib.optional (format == "jsonlz4") pkgs.python3Packages.lz4;
  } ./merge-config.py;
  generated = (pkgs.formats.json { }).generate "${name}.json" settings;
  checked =
    if schema == null then
      generated
    else
      validation.checkedJson {
        inherit name schema;
        file = generated;
      };
in
''
  run ${lib.getExe mergeConfig} ${
    lib.escapeShellArgs (
      [
        "--format"
        format
        "--settings"
        checked
        "--state"
        "${config.xdg.stateHome}/nix-config/merged/${name}.json"
        "--initial"
        (builtins.toJSON initial)
        path
      ]
      ++ lib.optionals (schema != null) [
        "--schema"
        schema
      ]
      ++ lib.concatMap (path: [
        "--merge-string-list"
        (builtins.toJSON path)
      ]) mergeStringLists
    )
  }
''
