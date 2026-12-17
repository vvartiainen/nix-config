#!/usr/bin/env bash
# Builds the guest's Home Manager configuration from the synced sources and
# activates it. Runs as `agent` in the guest. The Mac evaluates its guest's
# configuration itself; Windows has no Nix, so the guest does it here.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=nix/scripts/wsl/lib.sh
. "$here/lib.sh"

mapfile -t overrides < <(flake_overrides)
out=$(nix build --no-link --print-out-paths "${overrides[@]}" \
  "$flake#homeConfigurations.agent-vm.activationPackage")
HOME_MANAGER_BACKUP_EXT=before-nix "$out/activate"
