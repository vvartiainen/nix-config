{
  inputs,
  lib,
  pkgs,
  repoRoot,
  userName,
  ...
}:
let
  yabaiBin = "/opt/yabai/bin/yabai";
  servicePath = "${builtins.dirOf yabaiBin}:/etc/profiles/per-user/${userName}/bin:/run/current-system/sw/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
  label = "org.nixos.yabai";
in
{
  nixpkgs.overlays = [
    (_final: prev: {
      yabai = prev.yabai.overrideAttrs (old: {
        version =
          let
            source = builtins.readFile "${inputs.yabai-src}/src/yabai.c";
            part = name: builtins.head (builtins.match ".*#define ${name} +([0-9]+).*" source);
          in
          "${part "MAJOR"}.${part "MINOR"}.${part "PATCH"}";
        src = inputs.yabai-src;
        # `--load-sa` runs these as root and may keep the caller's PATH: use full paths.
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/sa.m \
            --replace-fail '"chmod +x"' '"/bin/chmod +x"' \
            --replace-fail '"codesign -f -s -"' '"/usr/bin/codesign -f -s -"' \
            --replace-fail '"rm -rf"' '"/bin/rm -rf"'
        '';
        meta = old.meta // {
          homepage = "https://github.com/Christian-SC26/yabai";
        };
      });
    })
  ];

  signedBinaries.yabai = {
    source = "${pkgs.yabai}/bin/yabai";
    path = yabaiBin;
    restart = false;
  };

  environment.systemPath = lib.mkBefore [ (builtins.dirOf yabaiBin) ];

  # No enableScriptingAddition: the sudoers rule must pin the stable binary.
  services.yabai = {
    enable = true;
    package = pkgs.yabai;
  };

  launchd.user.agents.yabai.serviceConfig = {
    ProgramArguments = lib.mkForce [ yabaiBin ];
    # Stable binary first, so `sudo yabai --load-sa` matches the sudoers rule.
    EnvironmentVariables.PATH = lib.mkForce servicePath;
    KeepAlive = lib.mkForce {
      PathState.${yabaiBin} = true;
    };
    # Without its Accessibility grant, yabai exits at once and prompts on every launch.
    ThrottleInterval = 10;
    StandardOutPath = "/tmp/yabai_${userName}.out.log";
    StandardErrorPath = "/tmp/yabai_${userName}.err.log";
  };

  # Never add a passwordless `--load-rfs` rule: it injects a library into an app as root.
  system.activationScripts.postActivation.text = lib.mkAfter ''
    yabaiBin="${yabaiBin}"
    sudoersDir="/private/etc/sudoers.d"
    sudoersFile="$sudoersDir/yabai"

    yabaiUseSa=1
    if /usr/bin/csrutil status | grep -q 'status: enabled'; then
      yabaiUseSa=
    fi

    yabaiHash=$(shasum -a 256 "$yabaiBin" | cut -d " " -f 1)
    sudoersRule="${userName} ALL=(root) NOPASSWD: sha256:$yabaiHash $yabaiBin --load-sa"

    # Write only on change: endpoint security tools may kill writers to sudoers.d.
    if [[ -z "$yabaiUseSa" ]]; then
      :
    elif [[ -f "$sudoersFile" && ! -L "$sudoersFile" ]] \
      && [[ "$(/usr/bin/stat -f '%Su:%Sg %Lp' "$sudoersFile")" == "root:wheel 440" ]] \
      && [[ "$(< "$sudoersFile")" == "$sudoersRule" ]]; then
      :
    else
      mkdir -p "$sudoersDir"
      # sudo ignores names containing a dot, so it never reads the partial file.
      sudoersTemp=$(mktemp "$sudoersDir/.yabai.XXXXXX")
      trap 'rm -f "$sudoersTemp"' EXIT

      printf '%s\n' "$sudoersRule" > "$sudoersTemp"
      chmod 0440 "$sudoersTemp"
      chown root:wheel "$sudoersTemp"
      /usr/sbin/visudo -cf "$sudoersTemp" > /dev/null
      mv -f "$sudoersTemp" "$sudoersFile"

      trap - EXIT
    fi

    yabaiUid=$(/usr/bin/id -u ${lib.escapeShellArg userName})
    if /bin/launchctl print "gui/$yabaiUid" >/dev/null 2>&1; then
      # Forks can share OSAX_VERSION, so --load-sa alone may reuse an incompatible payload.
      saHashFile=/Library/ScriptingAdditions/yabai.osax/Contents/nix-binary-sha256
      if [[ -n "$yabaiUseSa" ]] \
        && { [[ ! -f "$saHashFile" ]] || [[ "$(cat "$saHashFile")" != "$yabaiHash" ]]; }; then
        "$yabaiBin" --uninstall-sa
        # asuser: --load-sa needs root and the user's session to reach Dock.
        /bin/launchctl asuser "$yabaiUid" "$yabaiBin" --load-sa
        printf '%s\n' "$yabaiHash" > "$saHashFile"
      fi

      # Not `kickstart -k`: it blocks activation while yabai cannot start.
      /bin/launchctl kill SIGTERM "gui/$yabaiUid/${label}" 2>/dev/null || true
    fi
  '';

  home-manager.users.${userName} =
    { config, lib, ... }:
    let
      inherit (import ../../../lib/link-dotfiles.nix { inherit lib config repoRoot; }) linkTree;
    in
    {
      xdg.configFile = linkTree "yabai";

      programs.zsh.shellAliases = {
        reloadyabai = ''{ /usr/bin/csrutil status | grep -q 'status: enabled' || sudo yabai --load-sa; } && launchctl kickstart -k gui/"$(id -u)"/${label}'';
      };
    };
}
