# The agent VM's home configuration, evaluated for the Mac so the tests can
# build and apply its generated files without a Linux builder. Only the
# Linux-only services are off; the files the tests read do not depend on the
# platform beyond package paths.
agentVmHome:
let
  inherit
    (agentVmHome {
      system = "aarch64-darwin";
      modules = [
        (
          { lib, ... }:
          {
            services.rex.enable = lib.mkForce false;
            targets.genericLinux.enable = lib.mkForce false;
          }
        )
      ];
    })
    config
    ;
  activation = builtins.mapAttrs (_: entry: entry.data) config.home.activation;
  activationAfter = builtins.mapAttrs (_: entry: entry.after) config.home.activation;
in
{
  inherit (config.home) homeDirectory;
  # The credential proxy's config, as the Mac renders it to TOML.
  proxy = import ../../nix/modules/home/programs/ai/agent-vm/proxy.nix;
  # agentctl's hosted-mode config and placeholder token.
  agentHub = {
    config = "${config.xdg.configFile."agent-hub/config.json".source}";
    token = "${config.xdg.configFile."agent-hub/token".source}";
  };
  # fj's key file, with the placeholder token T3 Code reads.
  forgeKeys = "${config.xdg.dataFile."forgejo-cli/keys.json".source}";
  # Instruction files by home-relative path.
  instructions = builtins.mapAttrs (name: _: config.home.file.${name}.text) (
    builtins.removeAttrs config.home.file (
      builtins.filter (name: builtins.match ".*(AGENTS|CLAUDE)\\.md" name == null) (
        builtins.attrNames config.home.file
      )
    )
  );
  # Shell code that sets the proxy and its placeholders.
  sessionVariables = config.home.sessionVariablesExtra;
  homeSessionVariables = config.home.sessionVariables;
  # Claude's theme and keybindings, as the home links will point to them.
  claudeFiles = {
    theme = "${config.home.file.".claude/themes/catppuccin-mocha.json".source}";
    keybindings = "${config.home.file.".claude/keybindings.json".source}";
  };
  packages = map (package: package.pname or package.name) config.home.packages;
  # The `codex` on PATH and direnv's config, which hold the trust settings.
  codex = "${
    builtins.head (builtins.filter (package: package.name == "codex") config.home.packages)
  }/bin/codex";
  direnvConfig = "${config.xdg.configFile."direnv/direnv.toml".source}";
  # The skill checkout, and the skill links by home-relative path.
  skills = config.home.file.".local/share/agent-skills".source;
  skillLinks = builtins.mapAttrs (name: _: "${config.home.file.${name}.source}") (
    builtins.removeAttrs config.home.file (
      builtins.filter (name: builtins.match "\\.agents/skills/.*" name == null) (
        builtins.attrNames config.home.file
      )
    )
  );
  claudeSkillLinks = builtins.mapAttrs (name: _: "${config.home.file.${name}.source}") (
    builtins.removeAttrs config.home.file (
      builtins.filter (name: builtins.match "\\.claude/skills/.*" name == null) (
        builtins.attrNames config.home.file
      )
    )
  );
  hooks = config.agentHooks;
  # OpenCode's generated files by path under XDG_CONFIG_HOME, its package
  # and the variable that names its managed settings.
  opencode = {
    files = builtins.mapAttrs (name: _: "${config.xdg.configFile.${name}.source}") (
      builtins.removeAttrs config.xdg.configFile (
        builtins.filter (name: builtins.match "opencode/.*" name == null) (
          builtins.attrNames config.xdg.configFile
        )
      )
    );
    package = "${config.programs.opencode.package}";
    inherit (config.home.sessionVariables) OPENCODE_CONFIG;
  };
  activation = {
    inherit (activation)
      agentHooks
      agentSkillsClaude
      agentSkillsCodex
      agentSkillsInstall
      agentSkillsPi
      antigravityConfig
      claudeCodeSettings
      claudeCodeState
      codexConfig
      codexSkillsConfig
      piMcp
      piSettings
      t3CodeSettings
      piWebSearch
      ;
  };
  inherit activationAfter;
}
