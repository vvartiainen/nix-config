{ config }:
let
  # Claude's git checkout: sandboxes cannot write it, so a session cannot plant skills.
  root = "${config.programs.claude-code.configDir}/plugins/marketplaces/ville-skills/plugins";
  selection = import ./marketplace-skills.nix;
  clients = import ../agent-hub/clients.nix;
in
{
  # Shared sandbox read grant for the checkout.
  inherit root;
  extensions = [
    (clients.piExtension root)
    "${root}/dev-workflow/pi/compact-reminder.ts"
  ];
  paths = selection.paths root;
}
