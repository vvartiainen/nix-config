# The T3 Code and Rex servers on the tailnet, for the iPhone apps. Off until
# the VM is enrolled as the tagged node agent-vm: Rex refuses to start when
# its tailnet listener cannot reach tailscaled, which would take its SSH use
# down too. See docs/agents/agent-vm.md#tailnet.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = "$HOME/.t3";
  versions = "${home}/runtime/versions";

  # The newest complete runtime the desktop app's SSH launcher installed from
  # T3's release archive, the choice T3's own boot service makes. It follows
  # the app's version, which nixpkgs trails: after an app update, the next SSH
  # connection installs the new runtime and a restart of this unit runs it.
  start = pkgs.writeShellScript "t3code-start" ''
    version=$(
      for dir in "${versions}"/*/; do
        [ -x "$dir/t3" ] && [ -e "$dir/.install-complete" ] && ${lib.getExe' pkgs.coreutils "basename"} "$dir"
      done | ${lib.getExe' pkgs.coreutils "sort"} -V | ${lib.getExe' pkgs.coreutils "tail"} -n 1
    )
    if [ -z "$version" ]; then
      echo "no complete T3 runtime in ${versions}" >&2
      exit 1
    fi
    exec "${versions}/$version/t3" serve --host 127.0.0.1 --port 3773 \
      --base-dir "${home}" --no-browser --tailscale-serve
  '';
in
{
  options.agentVm.tailnet.enable = lib.mkEnableOption ''
    the T3 Code server, published with Tailscale Serve, and Rex's tailnet
    listener. Turn it on after enrolling the VM'';

  config = lib.mkIf config.agentVm.tailnet.enable {
    # The desktop app's SSH launcher adopts this server, because it reuses a
    # live server that ~/.t3/userdata/server-runtime.json names on 127.0.0.1.
    systemd.user.services.t3code = {
      Unit = {
        Description = "T3 Code server";
        # Until the desktop app first connects over SSH there is no runtime,
        # and the unit is skipped instead of failing.
        ConditionPathExistsGlob = "%h/.t3/runtime/versions/*/.install-complete";
      };
      Service = {
        # A login shell, as the SSH launcher uses, so threads get the same PATH
        # and variables as an SSH session, including the credential proxy.
        ExecStart = "${lib.getExe pkgs.zsh} -lc ${lib.escapeShellArg "exec ${start}"}";
        Restart = "always";
        RestartSec = 5;
        # Another server, such as one the desktop app started, owns ~/.t3.
        RestartPreventExitStatus = 78;
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Rex asks the guest's tailscaled who each caller is. The node is tagged
    # and has no owner, so it admits every caller the tailnet policy lets in.
    services.rex = {
      extraListen = [ "tailnet://:7297" ];
      extraArgs = [ "--tailnet-allow-identified" ];
    };
  };
}
