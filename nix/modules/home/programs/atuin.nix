{ lib, pkgs, ... }:
let
  # Keep at or above the version that last migrated the history database.
  atuinVersion = "18.28.0";

  system = pkgs.stdenv.hostPlatform.system;
  releaseAssets = {
    aarch64-darwin = {
      url = "https://github.com/atuinsh/atuin/releases/download/v${atuinVersion}/atuin-aarch64-apple-darwin.tar.gz";
      hash = "sha256-YL3xQ5KWipJoJfly4qcRnlK1jAjzPUWF3FO3Ijqw2Yg=";
    };
  };
  release = releaseAssets.${system} or (throw "No pinned atuin ${atuinVersion} binary for ${system}");

  atuinBinary = pkgs.stdenvNoCC.mkDerivation {
    pname = "atuin";
    version = atuinVersion;
    src = pkgs.fetchzip {
      inherit (release) url hash;
    };
    nativeBuildInputs = [ pkgs.installShellFiles ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 atuin $out/bin/atuin
      installShellCompletion --cmd atuin \
        --bash <($out/bin/atuin gen-completions -s bash) \
        --fish <($out/bin/atuin gen-completions -s fish) \
        --zsh <($out/bin/atuin gen-completions -s zsh)
      runHook postInstall
    '';
    meta = {
      mainProgram = "atuin";
    };
  };

  atuin = if pkgs.stdenv.hostPlatform.isDarwin then atuinBinary else pkgs.atuin;

  atuinSecrets = pkgs.writeShellApplication {
    name = "atuin-secrets";
    runtimeInputs = [
      atuin
      pkgs.gitleaks
      pkgs.jq
    ];
    text = builtins.readFile ./atuin/atuin-secrets.sh;
  };
in
{
  home.packages = [
    pkgs.gitleaks
    atuinSecrets
  ];

  # Exit code 127 means "command not found".
  programs.zsh.initContent = lib.mkAfter ''
    _zsh_autosuggest_strategy_atuin() {
      suggestion=$(ATUIN_QUERY="$1" atuin search --cmd-only --author '$all-user' \
        --exclude-exit 127 --limit 1 --search-mode prefix 2>/dev/null)
    }
  '';

  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    package = atuin;
    settings = {
      enter_accept = true;
      update_check = false;
      workspaces = true;
      filter_mode_shell_up_key_binding = "session";

      # Skips literal credentials; values starting with `$` are references and are kept.
      history_filter = [
        "(?i)\\w*(password|passwd|secret|token|api_?key)\\w*=[\"']?[^$\\s\"']"
        "(?i)authorization:\\s*(bearer|basic)\\s+[^$\\s]"
        "://[^/\\s:@]+:[^/\\s@$]+@"
      ];
    };
  };
}
