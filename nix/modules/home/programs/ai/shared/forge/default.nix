{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Self-hosted Forgejo. Repositories clone over its SSH port, which sandboxes
  # cannot use, and reach the same instance over HTTPS with a token.
  inherit (import ./host.nix) host sshPort;
  # `fj` reads its token from a data directory below the home directory and has
  # no override, so sandboxes get their own home with an agent-only token. The
  # user's own login under `~/Library/Application Support` stays untouched.
  relativeHome = ".local/share/agent-forge";
  agentHome = "${config.home.homeDirectory}/${relativeHome}";
  sshPrefix = "ssh://git@${host}:${toString sshPort}/";
  keystore = "${agentHome}/Library/Application Support/forgejo-cli.forgejo-cli/keys.json";
  # Answers git's credential requests from that key file, so sandboxed git needs
  # neither the keychain nor an SSH key.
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
  gitConfig =
    extra:
    pkgs.writeText "agent-forge.gitconfig" ''
      [include]
        path = "${config.home.homeDirectory}/.config/git/config"
      [credential "https://${host}"]
        helper =
        helper = ${lib.getExe credentialHelper}
      [url "https://${host}/"]
        insteadOf = ${sshPrefix}
      ${extra}
    '';
  # Claude still runs remote Git commands on the host. Keep SSH pushes
  # and private GitHub access there while sharing Forgejo reads.
  hostConfig = gitConfig ''
    [url "${sshPrefix}"]
      pushInsteadOf = ${sshPrefix}
  '';
  sandboxConfig = gitConfig ''
    [url "https://github.com/"]
      insteadOf = git@github.com:
      insteadOf = ssh://git@github.com/
  '';
  env = git: {
    GIT_CONFIG_GLOBAL = "${git}";
    FJ_FALLBACK_HOST = "https://${host}";
  };
in
{
  # Exact gateway tool names. New operations need review before auto-approval.
  mcpReads = map (name: "forgejo__${name}") [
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
    "repo_read"
    "search_issues"
    "search_repos"
    "tag_read"
    "wiki_read"
  ];

  inherit agentHome host keystore;
  keystoreDir = builtins.dirOf keystore;
  hostEnv = env hostConfig;
  sandboxEnv = env sandboxConfig;

  # fj locates its login relative to HOME. Change it only in the child
  # process so Git and the rest of the session keep their normal home.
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
