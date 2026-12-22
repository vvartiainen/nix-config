{ config }:
let
  # Source: Claude Code's git checkout of the ville-skills marketplace.
  # Activation (agent-skills.nix) already refreshes it, so Pi follows without
  # a second copy, flake input or manual step, and the path is stable (Claude
  # and Codex cache plugins under versioned directories). Claude's sandbox
  # denies writes to its plugin directory and the shared grant is read-only,
  # so a session cannot plant skills for later ones. Pi lists the checkout
  # only through the explicit skill paths below.
  root = "${config.programs.claude-code.configDir}/plugins/marketplaces/ville-skills/plugins";
  selection = import ./marketplace-skills.nix;
  clients = import ../agent-hub/agent-hub-clients.nix;
in
{
  # Shared sandbox read grant for the checkout.
  inherit root;
  # Pi has no hook commands, so the plugins ship extensions: one reports to
  # Agent Hub, the other repeats dev-workflow's reminder after a compaction.
  # Like the skills, they are listed explicitly.
  extensions = [
    (clients.piExtension root)
    "${root}/dev-workflow/pi/compact-reminder.ts"
  ];
  paths = selection.paths root;
}
