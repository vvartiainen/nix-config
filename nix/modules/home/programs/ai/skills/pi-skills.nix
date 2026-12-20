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
  # Pi has no hook commands, so the agent-hub plugin ships an extension that
  # reports to Agent Hub. Like the skills, it is listed explicitly.
  extensions = [ (clients.piExtension root) ];
  paths = selection.paths root;
}
