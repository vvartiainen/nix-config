{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (import ./host.nix) host sshPort;
  relativeHome = ".local/share/agent-forge";
  agentHome = "${config.home.homeDirectory}/${relativeHome}";
  sshPrefix = "ssh://git@${host}:${toString sshPort}/";
  keystore = "${agentHome}/Library/Application Support/forgejo-cli.forgejo-cli/keys.json";
  credentialHelper = pkgs.writeShellApplication {
    name = "git-credential-forgejo";
    runtimeInputs = [
      pkgs.gawk
      pkgs.jq
    ];
    text = ''
      FORGE_KEYSTORE=${lib.escapeShellArg keystore}
      export FORGE_KEYSTORE
    ''
    + builtins.readFile ./git-credential-forgejo.sh;
  };
  githubDir = "${agentHome}/gh";
  gh = pkgs.writeShellApplication {
    name = "gh";
    text = ''
      if [[ "''${NIX_CONFIG_AGENT_FORGE:-}" == 1 ]]; then
        unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN
        export GH_CONFIG_DIR="$HOME/${relativeHome}/gh"
        export GH_HOST=github.com GH_PROMPT_DISABLED=1
        # gh can consult the personal keychain when no file token exists.
        if ! ${lib.getExe pkgs.jq} -e '.["github.com"].oauth_token | strings | startswith("github_pat_")' \
            "$GH_CONFIG_DIR/hosts.yml" >/dev/null 2>&1; then
          echo "Missing agent GitHub token. See docs/runbooks/forge-token.md." >&2
          exit 1
        fi
      fi
      exec "${lib.getExe pkgs.gh}" "$@"
    '';
  };
  gitConfig = pkgs.writeText "agent-forge.gitconfig" ''
    [credential]
      helper =
      interactive = false
    [credential "https://${host}"]
      helper = ${lib.getExe credentialHelper}
    [credential "https://github.com"]
      helper = !${lib.getExe gh} auth git-credential
    [url "https://${host}/"]
      insteadOf = ${sshPrefix}
      insteadOf = git@${host}:
      insteadOf = ssh://git@${host}/
    [url "https://github.com/"]
      insteadOf = git@github.com:
      insteadOf = ssh://git@github.com/
      insteadOf = ssh://git@github.com:22/
      insteadOf = ssh://git@ssh.github.com:443/
    [protocol "ssh"]
      allow = never
  '';
in
{
  # Exact gateway tool names; new operations need review before auto-approval.
  mcpReads = map (name: "forgejo__${name}") [
    "actions_run_read"
    "branch_read"
    "commit_read"
    "get_dir_contents"
    "get_file_contents"
    "get_gitea_mcp_server_version"
    "get_repository_tree"
    "issue_read"
    "label_read"
    "list_issues"
    "list_pull_requests"
    "milestone_read"
    "project_read"
    "pull_request_read"
    "release_read"
    "repo_read"
    "search_issues"
    "search_repos"
    "tag_read"
    "wiki_read"
  ];

  inherit agentHome host keystore;
  keystoreDir = builtins.dirOf keystore;
  inherit gh githubDir;
  # Must load after repository config, so a local helper cannot supply a personal login first.
  env =
    base:
    let
      index = base.GIT_CONFIG_COUNT;
    in
    base
    // {
      NIX_CONFIG_AGENT_FORGE = "1";
      GIT_CONFIG_GLOBAL = "${config.home.homeDirectory}/.config/git/config";
      GIT_CONFIG_COUNT = toString (lib.toInt index + 1);
      "GIT_CONFIG_KEY_${index}" = "include.path";
      "GIT_CONFIG_VALUE_${index}" = "${gitConfig}";
      GIT_TERMINAL_PROMPT = "0";
      GIT_ASKPASS = "/usr/bin/false";
      FJ_FALLBACK_HOST = "https://${host}";
      GH_CONFIG_DIR = githubDir;
      GH_TOKEN = "";
      GITHUB_TOKEN = "";
    };

  # fj finds its login under HOME; override it for this child only.
  fj = pkgs.writeShellApplication {
    name = "fj";
    text = ''
      if [[ "''${NIX_CONFIG_AGENT:-}" == 1 ]]; then
        export HOME="$HOME/${relativeHome}"
      fi
      exec "${pkgs.forgejo-cli}/bin/fj" "$@"
    '';
  };
}
