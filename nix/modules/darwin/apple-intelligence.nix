{ lib, ... }:
let
  # Keys and asset types from github.com/omlahore/RemoveMacAI (MIT).
  identifier = "nix-config.apple-intelligence";

  # Keep UUIDs stable: a new profile version then replaces the old one.
  uuid =
    name:
    let
      h = builtins.hashString "sha1" name;
      s = start: len: builtins.substring start len h;
    in
    lib.toUpper "${s 0 8}-${s 8 4}-5${s 13 3}-8${s 17 3}-${s 20 12}";

  payload = suffix: type: name: {
    PayloadType = type;
    PayloadVersion = 1;
    PayloadIdentifier = "${identifier}.${suffix}";
    PayloadUUID = uuid "${identifier}.${suffix}";
    PayloadDisplayName = name;
  };

  blockedModelAssets = [
    "com.apple.MobileAsset.UAF.FM.GenerativeModels"
    "com.apple.MobileAsset.UAF.FM.Visual"
    "com.apple.MobileAsset.UAF.FM.CodeLM"
    "com.apple.MobileAsset.UAF.Photos.MagicCleanup"
    "com.apple.MobileAsset.UAF.Photos.SpatialPhotosRelive"
  ];

  restrictions = lib.genAttrs [
    "allowAssistant"
    "allowExternalIntelligenceIntegrations"
    "allowExternalIntelligenceIntegrationsSignIn"
    "allowWritingTools"
    "allowGenmoji"
    "allowImagePlayground"
    "allowMailSummary"
    "allowMailSmartReplies"
    "allowSafariSummary"
    "allowNotesTranscriptionSummary"
    "allowDiagnosticSubmission"
    "allowApplePersonalizedAdvertising"
    "allowSpotlightInternetResults"
  ] (_: false);

  forcedPreferences = {
    "com.apple.assistant.support" = {
      "Assistant Enabled" = false;
      # 2 opts out of Improve Siri & Dictation and Improve Search.
      "Siri Data Sharing Opt-In Status" = 2;
      "Search Queries Data Sharing Status" = 2;
    };
    "com.apple.lookup.shared".LookupSuggestionsDisabled = true;
    "com.apple.Siri" = {
      StatusMenuVisible = false;
      VoiceTriggerUserEnabled = false;
    };
    "group.com.apple.mail" = {
      DisableAutomaticMessageSummarization = true;
      PersonalizedSmartReplies = false;
    };
    "group.com.apple.usernoted".summarize_previews = false;
    "com.apple.MobileSMS".messageSummarizationEnabled = false;
    "com.apple.spatialphotosrelive".LocallyDisabled = true;
    "com.apple.MobileAsset" = lib.listToAttrs (
      map (
        type: lib.nameValuePair "DownloadServerBaseURLOverride-${type}" "https://127.0.0.1:9/blocked/"
      ) blockedModelAssets
    );
  };

  profile = {
    PayloadType = "Configuration";
    PayloadVersion = 1;
    PayloadIdentifier = identifier;
    PayloadUUID = uuid identifier;
    PayloadDisplayName = "Apple Intelligence off";
    PayloadDescription = "Turns off Siri, Apple Intelligence, Mac Analytics, personalized ads and sharing searches and recordings with Apple, and blocks Apple Intelligence model downloads. Managed by nix-config; remove this profile to undo.";
    PayloadScope = "System";
    PayloadRemovalDisallowed = false;
    PayloadContent = [
      (payload "restrictions" "com.apple.applicationaccess" "Restrictions" // restrictions)
    ]
    ++ lib.mapAttrsToList (
      domain: settings:
      payload "preferences.${domain}" "com.apple.ManagedClient.preferences" "Forced settings: ${domain}"
      // {
        PayloadContent.${domain}.Forced = [ { mcx_preference_settings = settings; } ];
      }
    ) forcedPreferences;
  };
in
{
  environment.etc."apple-intelligence.mobileconfig".text = lib.generators.toPlist {
    escape = true;
  } profile;
}
