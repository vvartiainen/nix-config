{ lib, userName, ... }:
let
  cmd = 1048576;
  option = 524288;
  shift = 131072;

  # Character code, virtual key code, modifier mask; 32 and 49 are Space.
  spaceHotkey = enabled: modifiers: {
    inherit enabled;
    value = {
      type = "standard";
      parameters = [
        32
        49
        modifiers
      ];
    };
  };

  asUser = ''/bin/launchctl asuser "$(id -u -- ${userName})" sudo --user=${userName} --'';
in
{
  system.defaults.CustomUserPreferences = {
    "com.apple.Spotlight" = {
      PasteboardHistoryEnabled = true;
      DisabledUTTypes = [ ];
      # Enabled exclusion rules.
      EnabledPreferenceRules = [
        "Custom.relatedContents"
        "System.files"
        "System.folders"
        "System.iphoneApps"
        "System.menuItems"
      ];
    };

    "com.apple.symbolichotkeys".AppleSymbolicHotKeys = {
      # Spotlight search: Cmd+Option+Space.
      "64" = spaceHotkey true (cmd + option);
      # Finder search window: off.
      "65" = spaceHotkey false (cmd + shift);
    };
  };

  system.activationScripts.postActivation.text = lib.mkAfter ''
    # mdutil acts on whole volumes: touch /nix only when it is mounted separately.
    if /sbin/mount | /usr/bin/grep -q ' on /nix ('; then
      if LC_ALL=C /usr/bin/mdutil -s /nix 2>/dev/null \
        | /usr/bin/grep -Fq 'Indexing enabled.'; then
        /usr/bin/mdutil -i off /nix \
          || echo "warning: failed to disable Spotlight indexing for /nix" >&2
      fi
    fi

    ${asUser} defaults -currentHost write com.apple.Spotlight MenuItemHidden -bool true
    ${asUser} /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
  '';
}
