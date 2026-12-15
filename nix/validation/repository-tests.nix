{
  pkgs,
  darwin,
  agentVmHome,
}:
let
  python = import ./python.nix { inherit pkgs; };
  fixture = import ../../tests/ai/permission-fixture.nix darwin // {
    agentVm = import ../../tests/ai/agent-vm-fixture.nix agentVmHome;
  };
  policy = pkgs.writeText "repository-permission-fixture.json" (builtins.toJSON fixture);
  devShell = import ../dev-shell.nix pkgs;
in
pkgs.writeShellApplication {
  name = "nix-config-test";
  runtimeInputs = [ python ] ++ devShell.tools;
  text = ''
    export AI_PERMISSION_FIXTURE=${policy}
    export SAFEHOUSE=${pkgs.lib.getExe pkgs.agent-safehouse}
    exec ${python}/bin/python3 -B scripts/behavior-tests.py "$@"
  '';
}
