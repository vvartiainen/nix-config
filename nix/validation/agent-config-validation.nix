{ pkgs }:
let
  schemas = {
    # Match the Homebrew Codex CLI.
    codex = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/openai/codex/rust-v0.172.0/codex-rs/core/config.schema.json";
      hash = "sha256-UvuWsf95pRv5zjFpWkoi1OgPV1kdkbrVdHtlf05hK6w=";
    };
    claude = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/SchemaStore/schemastore/bf7c6745505ccace5568dc0d7f4ae29647e9b41a/src/schemas/json/claude-code-settings.json";
      hash = "sha256-8m8CitlKHioo6drR+AgyqxlqjggL06fXoy5kKKFeBhE=";
    };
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
    # onFailure is supported for command and HTTP hooks since 2.1.295.
    # MCP tool hooks gain it in 2.1.328. Revisit once upstream adds it.
    jq -e '[.["$defs"].hookCommand.anyOf[] | select(.properties.onFailure)] | length == 0' \
      "$out/claude.json" >/dev/null
    jq '
        .["$defs"].hookCommand.anyOf |= map(
          if (.properties.type.const | IN("command", "http"))
          then .properties.onFailure = {
            type: "string",
            enum: ["continue", "block"],
            description: "Whether the triggering action goes ahead when the hook fails"
          }
          else . end)
        # 2.1.251 added hooks around model switches.
        | .properties.hooks.properties.PreModelSwitch //= {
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
    jq -e '[.["$defs"].hookCommand.anyOf[] | select(.properties.onFailure)] | length == 2' \
      claude.json >/dev/null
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
      cp ${../modules/home/programs/ai/shared/cleanup-agent-config.py} cleanup-agent-config.py
      cp ${../../tests/ai/test_cleanup_agent_config.py} test_cleanup_agent_config.py
      cp ${../../tests/ai/test_agent_config_validation.py} test_agent_config_validation.py
      export PYTHONPATH="$PWD''${PYTHONPATH:+:$PYTHONPATH}"
      export CLEANUP_AGENT_CONFIG="$PWD/cleanup-agent-config.py"
      export MERGE_CONFIG=${../modules/home/merge-config.py}
      ${pkgs.python3.interpreter} -m unittest discover -v
    '';
    pythonImportsCheck = [ "agent_config_validation" ];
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
