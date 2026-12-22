{ pkgs }:
let
  schemas = {
    codex = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/openai/codex/rust-v0.172.0/codex-rs/core/config.schema.json";
      hash = "sha256-UvuWsf95pRv5zjFpWkoi1OgPV1kdkbrVdHtlf05hK6w=";
    };
    claude = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/SchemaStore/schemastore/5e3e9063eb6dc7aec2bbe2cbbf851533610af7b7/src/schemas/json/claude-code-settings.json";
      hash = "sha256-H7fVciYosxxgjKXC+GpD/7CSz+4yqbhzv6eAxuC4aT0=";
    };
    antigravity-hooks = ./antigravity-hooks.schema.json;
    # The schema the installed OpenCode release ships.
    opencode = pkgs.opencode.passthru.jsonschema.config;
  }
  // builtins.listToAttrs (
    map
      (name: {
        name = "pi-${name}";
        value = "${pkgs.pi-coding-agent}/lib/node_modules/pi-monorepo/schemas/${name}.schema.json";
      })
      [
        "settings"
        "keybindings"
        "models"
        "theme"
      ]
  );
  # Keep only schema JSON in the validator's runtime closure, rather than
  # pulling the Pi executable into every merge helper.
  bundle = pkgs.runCommandLocal "agent-config-schemas" { nativeBuildInputs = [ pkgs.jq ]; } ''
    mkdir -p "$out"
    ${builtins.concatStringsSep "\n" (
      map (name: ''cp ${schemas.${name}} "$out/${name}.json"'') (builtins.attrNames schemas)
    )}
    # Fill gaps in SchemaStore for Homebrew Claude Code 2.1.326.
    jq '
        # 2.1.251 added hooks around model switches.
        .properties.hooks.properties.PreModelSwitch //= {
            type: "array",
            items: {"$ref": "#/$defs/hookMatcher"}
          }
        | .properties.hooks.properties.PostModelSwitch //= {
            type: "array",
            items: {"$ref": "#/$defs/hookMatcher"}
          }
        # 2.1.281 added attribution: false alongside the object form.
        | .properties.attribution |= if .type == "object"
          then {anyOf: [., {const: false}]}
          else . end
      ' "$out/claude.json" > claude.json
    mv claude.json "$out/claude.json"
  '';
  manifest = pkgs.writeText "agent-config-schemas.json" (
    builtins.toJSON (builtins.mapAttrs (name: _: "${bundle}/${name}.json") schemas)
  );
  validation = pkgs.python3Packages.buildPythonPackage {
    pname = "agent-config-validation";
    version = "1";
    format = "other";
    dontUnpack = true;
    dependencies = with pkgs.python3Packages; [
      jsonschema
      json5
    ];
    doCheck = true;
    nativeCheckInputs = with pkgs.python3Packages; [
      lz4
      tomli-w
      tomlkit
    ];
    checkPhase = ''
      cp ${./agent_config_validation.py} agent_config_validation.py
      cp ${manifest} agent-config-schemas.json
      cp ${../modules/home/programs/ai/config/cleanup-agent-config.py} cleanup-agent-config.py
      cp ${../../tests/ai/test_cleanup_agent_config.py} test_cleanup_agent_config.py
      cp ${../../tests/ai/test_agent_config_validation.py} test_agent_config_validation.py
      export PYTHONPATH="$PWD''${PYTHONPATH:+:$PYTHONPATH}"
      export CLEANUP_AGENT_CONFIG="$PWD/cleanup-agent-config.py"
      export MERGE_CONFIG=${../modules/home/merge-config.py}
      ${pkgs.python3.interpreter} -m unittest discover -v
    '';
    pythonImportsCheck = [ "agent_config_validation" ];
    # Copy a generated JSON file, failing the build if it breaks the schema.
    passthru.checkedJson =
      {
        name,
        file,
        schema,
      }:
      pkgs.runCommandLocal "${name}-validated.json" { } ''
        ${
          pkgs.python3.withPackages (_: [ validation ])
        }/bin/python3 -c 'from agent_config_validation import load, validate; import sys; validate(load(sys.argv[1]), sys.argv[2], sys.argv[1])' \
          ${file} ${pkgs.lib.escapeShellArg schema}
        cp ${file} "$out"
      '';
    passthru.validator =
      pkgs.writers.writePython3Bin "validate-agent-config"
        {
          libraries = [ validation ];
        }
        ''
          from agent_config_validation import main

          main()
        '';
    installPhase = ''
      mkdir -p "$out/${pkgs.python3.sitePackages}"
      cp ${./agent_config_validation.py} "$out/${pkgs.python3.sitePackages}/agent_config_validation.py"
      cp ${manifest} \
        "$out/${pkgs.python3.sitePackages}/agent-config-schemas.json"
    '';
  };
in
validation
