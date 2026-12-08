{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  home = config.home.homeDirectory;
  policy = import ../permissions/default.nix { inherit lib config; };
  # The same writable code roots the agent sandboxes grant, the tool install
  # directories among their writable caches, and each client's transcripts.
  spec = pkgs.writeText "agent-audit.json" (
    builtins.toJSON {
      codeRoots = [ (builtins.dirOf repoRoot) ] ++ policy.paths.worktreeRoots;
      installDirs = [
        { path = policy.caches.agentBin; }
        { path = "${home}/.local/bin"; }
        { path = "${home}/golang/bin"; }
        { path = "${home}/.cargo/bin"; }
        { path = "${home}/Library/pnpm"; }
        { path = "${config.xdg.dataHome}/uv/tools"; }
        { path = "${home}/Library/Application Support/pipx/venvs"; }
        {
          # Tool and version.
          path = "${config.xdg.dataHome}/mise/installs";
          depth = 2;
        }
      ];
      transcripts = {
        claude = [ "${config.programs.claude-code.configDir}/projects" ];
        codex = [ "${home}/.codex/sessions" ];
        pi = [ "${config.programs.pi-coding-agent.configDir}/sessions" ];
      };
    }
  );
in
{
  home.packages = [
    (pkgs.writeShellApplication {
      name = "agent-audit";
      runtimeInputs = [ pkgs.git ];
      text = ''
        exec ${lib.getExe pkgs.python3} -I ${./agent-audit.py} ${spec} "$@"
      '';
    })
  ];
}
