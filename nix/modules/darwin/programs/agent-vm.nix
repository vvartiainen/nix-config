{
  config,
  inputs,
  lib,
  pkgs,
  userName,
  ...
}:
let
  cfg = config.agentVm;
  name = "agent-vm";
  instance = "agent";
  # Guest traffic leaves the Mac as this user's sockets, which is what the
  # fence matches. The account also keeps the VM away from the owner's files.
  serviceUser = "_agentvm";
  # Next to the rosetta-builder account (349), below the Nix build users.
  serviceId = 348;
  stateDir = "/var/lib/${name}";
  limaHome = "${stateDir}/lima";
  clientKey = "${config.users.users.${userName}.home}/.ssh/${name}";
  proxyPort = 3128;
  fenceAnchor = "com.apple/${name}";
  lab = import ../../home/programs/ai/agent-vm/lab.nix;

  # The proxy refuses private upstreams, so each one the guest may use is
  # named here. The forge token is a secret the owner stores in the proxy.
  proxyConfig = (pkgs.formats.toml { }).generate "agent-proxy.toml" {
    proxy.allow_private = [
      lab.forge.host
      lab.mcpNixos
    ];
    services.forgejo.hosts = [ lab.forge.host ];
  };

  limaConfig = (pkgs.formats.yaml { }).generate "${name}.yaml" {
    vmType = "vz";
    arch = "aarch64";
    images = [
      {
        location = "https://cloud-images.ubuntu.com/releases/resolute/release-20261129/ubuntu-26.04-server-cloudimg-arm64.img";
        arch = "aarch64";
        digest = "sha256:acb311a9343b123eab094ffd2bc21ba29dea96a39d40f24f0aff3feef1492a89";
      }
    ];
    inherit (cfg) cpus memory disk;
    user = {
      name = "agent";
      home = "/home/agent";
      uid = 1000;
    };
    mounts = [ ];
    containerd = {
      system = false;
      user = false;
    };
    ssh = {
      localPort = cfg.sshPort;
      # Authorizes the owner's public key, which the start script copies there.
      loadDotSSHPubKeys = true;
      forwardAgent = false;
    };
    # Removes the route from the guest to services on the Mac's loopback.
    networkOpts.hostLoopback = false;
    # Lima would otherwise open every port the guest binds on the Mac's
    # loopback, where it could pose as a local service. A rule matches one
    # guest address, so each loopback and wildcard address needs its own.
    portForwards =
      map
        (guestIP: {
          inherit guestIP;
          guestPortRange = [
            1
            65535
          ];
          proto = "any";
          ignore = true;
        })
        [
          "127.0.0.1"
          "0.0.0.0"
          "::1"
          "::"
        ];
    vmOpts.vz.rosetta = {
      enabled = true;
      binfmt = true;
    };
    provision = [
      {
        mode = "system";
        script = builtins.readFile ./agent-vm/provision.sh;
      }
    ];
  };

  # Lima's user-mode network cannot filter destinations, so pf refuses new
  # connections from the service account to everything that is not public.
  fenceRules = pkgs.writeText "${name}-fence.conf" ''
    table <agent_vm_private> const { 10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, \
      172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 255.255.255.255, \
      fc00::/7, fe80::/10, ff00::/8 }
    block return out quick proto tcp to <agent_vm_private> flags S/SA user ${serviceUser}
    block return out quick proto udp to <agent_vm_private> user ${serviceUser}
  '';

  runVm = pkgs.writeShellScript "${name}-run" ''
    set -euo pipefail
    export LIMA_HOME=${limaHome}
    export PATH=${
      lib.makeBinPath [
        pkgs.lima
        pkgs.openssh
        pkgs.coreutils
      ]
    }:/usr/bin:/bin:/usr/sbin:/sbin
    cd ${stateDir}

    if [ -d "$LIMA_HOME/${instance}" ]; then
      # Applies changed settings without recreating the disk.
      cp ${limaConfig} "$LIMA_HOME/${instance}/lima.yaml"
    else
      limactl create --name=${instance} --tty=false ${limaConfig}
    fi
    exec limactl start --foreground --tty=false ${instance}
  '';

  # The instance belongs to the service account, so plain `limactl` cannot
  # see it.
  limactl = pkgs.writeShellScriptBin "${name}-limactl" ''
    cd /
    exec /usr/bin/sudo -H -u ${serviceUser} /usr/bin/env LIMA_HOME=${limaHome} \
      ${lib.getExe' pkgs.lima "limactl"} "$@"
  '';

  # Vite needs a writable project for its local socket bridge and Node dependencies.
  proxyUi = pkgs.writeShellScriptBin "${name}-proxy-ui" ''
    set -euo pipefail
    export PATH=${
      lib.makeBinPath [
        pkgs.nodejs
        pkgs.pnpm
        pkgs.coreutils
      ]
    }:/usr/bin:/bin:/usr/sbin:/sbin
    src=${inputs.agent-secret-proxy.outPath}/ui
    cache=''${XDG_CACHE_HOME:-$HOME/Library/Caches}/nix-config/${name}-proxy-ui
    ui="$cache/${builtins.baseNameOf inputs.agent-secret-proxy.outPath}-${pkgs.nodejs.version}"

    if [ ! -d "$ui" ]; then
      mkdir -p "$cache"
      stage=$(mktemp -d "$cache/.install.XXXXXXXX")
      trap 'rm -rf "$stage"' EXIT
      cp -R "$src/." "$stage/"
      chmod -R u+w "$stage"
      (cd "$stage" && pnpm install --frozen-lockfile)
      # A concurrent launch can finish installing this revision first.
      mv -Tn "$stage" "$ui" || test -d "$ui"
      rm -rf "$stage"
      trap - EXIT
    fi

    cd "$ui"
    exec pnpm run dev
  '';

  start = pkgs.writeShellScript "${name}-start" ''
    set -euo pipefail
    # Before the VM, so the guest never runs without the fence.
    /sbin/pfctl -q -a ${fenceAnchor} -f ${fenceRules}
    /sbin/pfctl -q -E

    /usr/bin/install -d -o ${serviceUser} -g ${serviceUser} -m 0750 ${stateDir} ${stateDir}/.ssh
    if [ ! -f ${clientKey} ]; then
      /usr/bin/sudo -u ${userName} /usr/bin/ssh-keygen -q -t ed25519 -N "" -C ${name} -f ${clientKey}
    fi
    /usr/bin/install -o ${serviceUser} -g ${serviceUser} -m 0644 ${clientKey}.pub ${stateDir}/.ssh/${name}.pub

    exec /usr/bin/sudo -H -u ${serviceUser} ${runVm}
  '';
in
{
  imports = [ inputs.agent-secret-proxy.darwinModules.default ];

  options.agentVm = {
    cpus = lib.mkOption {
      type = lib.types.ints.positive;
      default = 8;
      description = "Virtual CPUs. They are shared with the Mac, not reserved.";
    };
    memory = lib.mkOption {
      type = lib.types.str;
      default = "12GiB";
      description = "Guest memory. The Mac gives it up as the guest touches it and gets it back when the VM stops.";
    };
    disk = lib.mkOption {
      type = lib.types.str;
      default = "50GiB";
      description = "Upper bound of the sparse disk image, which holds the repositories, the Nix store and Docker data.";
    };
    sshPort = lib.mkOption {
      type = lib.types.port;
      default = 2223;
      description = "Port on the Mac's loopback that reaches the guest's SSH server.";
    };
  };

  config = {
    users = {
      knownUsers = [ serviceUser ];
      knownGroups = [ serviceUser ];
      groups.${serviceUser}.gid = serviceId;
      users.${serviceUser} = {
        uid = serviceId;
        gid = serviceId;
        home = stateDir;
        shell = "/usr/bin/false";
        isHidden = true;
      };
    };

    launchd.daemons.${name} = {
      # `command` waits for the Nix volume. At boot launchd can load the
      # daemon first, mark the store path missing and never run it.
      command = "${start}";
      serviceConfig = {
        RunAtLoad = true;
        StandardOutPath = "/var/log/${name}.log";
        StandardErrorPath = "/var/log/${name}.log";
      };
    };

    environment.systemPackages = [
      limactl
      proxyUi
    ];

    environment.etc."ssh/ssh_config.d/100-${name}.conf".text = ''
      Host ${name}
        Hostname 127.0.0.1
        Port ${toString cfg.sshPort}
        User agent
        IdentityFile ${clientKey}
        IdentitiesOnly yes
        ForwardAgent no
        HostKeyAlias ${name}
        UserKnownHostsFile ~/.ssh/known_hosts.${name}
        StrictHostKeyChecking accept-new
    '';

    services.agent-proxy = {
      enable = true;
      configFile = proxyConfig;
      # The guest reaches it through the tunnel below, so nothing else on the
      # network needs the port.
      extraArgs = [
        "--listen"
        "127.0.0.1:${toString proxyPort}"
      ];
    };

    # The guest has no route to the Mac, so the Mac opens the path: the
    # proxy appears on the guest's own loopback while this runs.
    launchd.user.agents."${name}-proxy-tunnel".serviceConfig = {
      ProgramArguments = [
        "/usr/bin/ssh"
        "-N"
        "-o"
        "BatchMode=yes"
        "-o"
        "ExitOnForwardFailure=yes"
        "-o"
        "ServerAliveInterval=15"
        "-R"
        "127.0.0.1:${toString proxyPort}:127.0.0.1:${toString proxyPort}"
        name
      ];
      KeepAlive = true;
      ThrottleInterval = 15;
    };
  };
}
