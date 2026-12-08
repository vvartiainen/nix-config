{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.onepassword;
  git = config.programs.git;

  # The app reads ~/.config/1Password/ssh/agent.toml; launchd gives it no
  # XDG_CONFIG_HOME.
  agentConfigPath = "${config.home.homeDirectory}/.config/1Password/ssh/agent.toml";
  agentConfig = (pkgs.formats.toml { }).generate "agent.toml" {
    ssh-keys = map (lib.filterAttrs (_: value: value != null)) cfg.sshAgent.keys;
  };

  keyType = lib.types.submodule {
    options = lib.genAttrs [ "item" "vault" "account" ] (
      field:
      lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Name or ID of the ${field} to match.";
      }
    );
  };
in
{
  # Host values such as keys, items and vaults come from host data.
  options.programs.onepassword = {
    signingKey = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA...";
      description = ''
        Public key of the 1Password SSH item that signs Git commits and tags.
        Null leaves signing off.
      '';
    };

    sshAgent.keys = lib.mkOption {
      type = lib.types.listOf keyType;
      default = [ ];
      example = [
        {
          item = "GitHub";
          vault = "Private";
        }
        { vault = "Work"; }
      ];
      description = ''
        `[[ssh-keys]]` entries for the SSH agent's agent.toml, in the order the
        agent offers them. Empty leaves the file unmanaged.
      '';
    };
  };

  config = lib.mkMerge [
    {
      home.sessionVariables = {
        SSH_AUTH_SOCK = "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";
      };
    }

    (lib.mkIf (cfg.signingKey != null) {
      programs.git.signing = {
        format = "ssh";
        key = cfg.signingKey;
        signer = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
        signByDefault = true;
        # Lets `git log --show-signature` verify own commits locally; any
        # principal when no Git email is set.
        allowedSigners = "${git.settings.user.email or "*"} ${cfg.signingKey}\n";
      };
    })

    (lib.mkIf (cfg.sshAgent.keys != [ ]) {
      assertions = [
        {
          assertion = lib.all (key: lib.any (value: value != null) (lib.attrValues key)) cfg.sshAgent.keys;
          message = "programs.onepassword.sshAgent.keys: each entry needs an item, vault or account.";
        }
      ];

      # A regular file, not a store link: the app writes this file from its
      # "Configure for SSH Agent" action. Edits made there last until the next
      # switch.
      home.activation.onepasswordAgentConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        target=${lib.escapeShellArg agentConfigPath}
        if ! cmp -s ${agentConfig} "$target"; then
          if [ -e "$target" ]; then
            run cp "$target" "$target.backup-before-nix"
          fi
          run mkdir -p "$(dirname "$target")"
          run install -m 600 ${agentConfig} "$target"
        fi
      '';
    })
  ];
}
