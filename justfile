# Only development recipes use [script]: they run in one pinned shell, and
# nested calls reuse this worktree's shell. Host administration keeps the
# caller's environment, including when bootstrapping or rolling back.
set positional-arguments
set script-interpreter := ["sh", "-c", '''
  set -- bash -euo pipefail "$@"
  if [ "${NIX_CONFIG_DEV_ROOT:-}" != "$(pwd -P)" ]; then
    exec nix develop --option warn-dirty false --command "$@"
  fi
  exec "$@"
''', "just"]

host := env("HOST", `hostname`)
host_dir := home_directory() / ".config/nix-config-host"
host_flags := "--override-input host 'path:" + host_dir + "'"
fixture_flags := "--override-input host 'path:" + justfile_directory() + "/nix/fixtures/host'"
# Credential proxy services the agent VM gets. Export AGENT_VM_SERVICES for
# a different list.
agent_vm_services := env("AGENT_VM_SERVICES", "claude-code,codex,deepseek,forgejo,opencode-go,agent-hub")

# List recipes by group.
[private]
default:
    @just --list --unsorted

[private]
require-host:
    @test -e '{{ host_dir }}/default.nix' || { echo "No host data at {{ host_dir }}/default.nix; run \`just init-host\` (see README)." >&2; exit 1; }

# Create the host data file if missing.
[group('setup')]
init-host host=host:
    #!/usr/bin/env bash
    set -euo pipefail
    dir='{{ host_dir }}'
    file="$dir/default.nix"
    if [ -e "$file" ]; then
      echo "$file already exists" >&2
      exit 0
    fi
    user=$USER
    hostName='{{ host }}'
    repoRoot='{{ justfile_directory() }}'
    # Nested virtualization needs M3+ and macOS 15+.
    nested=false
    gen=$(sysctl -n machdep.cpu.brand_string 2>/dev/null | sed -nE 's/^Apple M([0-9]+).*/\1/p' || true)
    os=$(sw_vers -productVersion | cut -d. -f1)
    if [ "${gen:-0}" -ge 3 ] && [ "$os" -ge 15 ]; then
      nested=true
    fi
    mkdir -p "$dir"
    cat > "$file" <<EOF
    {
      userName = "$user";
      hostName = "$hostName";
      repoRoot = "$repoRoot";
      nestedVirtualization = $nested;
      agentHub = false;
      # Needs Forgejo access for agent-secret-proxy, agent-hub and agent-skills.
      agentVm = false;
      # Private modules that stay out of the repo.
      darwinModules = [ ];
      homeModules = [ ];
    }
    EOF
    echo "Wrote $file" >&2

# Bootstrap nix-darwin from this flake.
[group('setup')]
bootstrap host=host: (init-host host)
    sudo nix run nix-darwin -- switch --flake '.#{{ host }}' {{ host_flags }}

# Trust a remote SSH host key in the private host config (see docs/agents/permissions.md).
[group('setup')]
known-host *args:
    python3 nix/scripts/known-host.py --host-dir {{ quote(host_dir) }} {{ args }}

# Prepare a worktree: activate Git hooks and install TypeScript dependencies.
[group('setup')]
[script]
setup:
    scripts/git-hooks.sh
    pnpm install --frozen-lockfile
    echo "Worktree ready"

# treefmt.toml lists the formatters.
[doc('Format in place: the whole tree, or the named files and directories.')]
[group('check')]
[script]
fmt *path:
    treefmt "$@"

# Check both Vicinae extensions against their SDK.
[group('check')]
[script]
typecheck:
    if [[ ! -x node_modules/.bin/tsc ]]; then
      echo "Missing TypeScript dependencies. Run just setup." >&2
      exit 1
    fi
    pnpm run typecheck

# A part is config or repo.
[doc('Linters and syntax checks: every part, or the named parts and files.')]
[group('check')]
[script]
lint *target:
    scripts/lint.sh "$@"

[doc('Unit tests: every part, or the named ones.')]
[group('check')]
[script]
test *part:
    scripts/unit.sh "$@"

# The Stop hook runs `just check changed`.
[doc('Format check, lint, type checking and unit tests: every part, the named ones, or `changed`.')]
[group('check')]
[script]
check *part:
    scripts/check.sh "$@"

[private]
[script]
agent-stop:
    scripts/agent-stop-hook.sh

[private]
[script]
agent-edit:
    scripts/agent-edit-hook.sh

# Whitespace errors, secrets and lint findings in what the commit records.
[private]
[script]
pre-commit:
    . scripts/lib.sh
    diff_check --cached || failed=1
    betterleaks git "${betterleaks_scan[@]}" --pre-commit --staged . || failed=1
    mapfile -d '' -t staged < <(git diff --cached --name-only --diff-filter=d -z)
    if ((${#staged[@]})); then
      # Lint the index, not the worktree. All of it, so relative Markdown
      # links to unchanged files resolve.
      snapshot=$(mktemp -d)
      trap 'rm -rf "$snapshot"' EXIT
      git checkout-index --all --prefix="$snapshot/"
      (cd "$snapshot" && scripts/lint.sh "${staged[@]}") || failed=1
    fi
    exit "$failed"

# The fast suites plus the schema, policy and Kitty runtime suites.
[doc('Full behavior suites with pinned schemas, dependencies and synthetic policy; needs Kitty on PATH.')]
[group('check')]
integration:
    nix run '.#test-repository' {{ fixture_flags }} -- --full

# See docs/maintenance.md for the synthetic root and plugin prerequisites.
[doc('Host runtime tests: Safehouse and Neovim.')]
[group('check')]
test-runtime:
    nix run '.#test-repository' {{ fixture_flags }} -- --integration

# Evaluate public modules using synthetic host data, without building/applying.
[group('check')]
[script]
check-fixture:
    statix check .
    nix eval --raw '.#darwinConfigurations.agent-fixture.system.drvPath' {{ fixture_flags }}
    nix eval --raw '.#homeConfigurations.agent-vm.activationPackage.drvPath' {{ fixture_flags }}

# Build the public fixture without applying it or creating a result symlink.
[group('check')]
build-fixture:
    nix build --no-link '.#darwinConfigurations.agent-fixture.system' {{ fixture_flags }}

# Lint nix files and evaluate the darwin system derivation.
[group('system')]
check-host host=host: require-host
    statix check .
    nix eval --raw '.#darwinConfigurations.{{ host }}.system.drvPath' {{ host_flags }}
    just validate-agent-config

# Build without applying, showing package changes against the active system.
[group('system')]
build host=host: require-host
    nh darwin build . --hostname '{{ host }}' --out-link result --diff always {{ host_flags }}
    just validate-agent-config

# Apply the nix-darwin configuration (skip_homebrew=1 skips brew bundle).
[group('system')]
switch host=host skip_homebrew="0": require-host
    printf '%s\n' {{ quote(skip_homebrew) }} | sudo tee /tmp/nix-darwin-skip-homebrew >/dev/null
    nh darwin switch . --hostname '{{ host }}' {{ host_flags }}

# Show nix-darwin generations.
[group('system')]
generations:
    sudo darwin-rebuild --list-generations

# Roll back to the previous nix-darwin generation.
[group('system')]
rollback:
    sudo darwin-rebuild switch --rollback

# Roll back to a specific nix-darwin generation.
[group('system')]
rollback-to generation:
    sudo darwin-rebuild switch --switch-generation '{{ generation }}'

# Update flake inputs. With none given, update all that the host data uses.
[group('maintenance')]
up *inputs: require-host
    #!/usr/bin/env bash
    set -euo pipefail
    inputs=({{ inputs }})
    if [ ${#inputs[@]} -eq 0 ]; then
      # Input names never contain spaces, so word splitting is safe here.
      inputs=($(HOST_DIR='{{ host_dir }}' nix eval --raw --impure \
        --file nix/scripts/update-inputs.nix))
    fi
    nix flake update "${inputs[@]}"

# Weekly automatic gc runs as root only and keeps user (Home Manager) generations.
# Remove system and user generations older than 7 days (keeping at least 3), then collect garbage.
[group('maintenance')]
clean:
    nh clean all --keep-since 7d --keep 3

# Start the VZ linux-builder VM for KVM tests (docs/programs/linux-builders.md).
[group('linux-builder')]
builder-start:
    sudo launchctl kickstart system/org.nixos.linux-builder

# Stop the VZ linux-builder VM; its disk is kept.
[group('linux-builder')]
builder-stop:
    sudo launchctl kill SIGTERM system/org.nixos.linux-builder

# Restart the VZ linux-builder VM.
[group('linux-builder')]
builder-restart:
    sudo launchctl kickstart -k system/org.nixos.linux-builder

# Delete the VZ linux-builder disk; the next start boots a fresh one.
[group('linux-builder')]
builder-reset: builder-stop
    sudo sh -c 'rm -f /var/lib/linux-builder/*.img'

# Show whether the VZ linux-builder VM is running.
[group('linux-builder')]
builder-status:
    launchctl print system/org.nixos.linux-builder | grep -E '^[[:space:]](state|pid) ='

# Start the Rosetta builder VM; builds also start it on demand.
[group('rosetta-builder')]
rosetta-builder-start:
    sudo launchctl kickstart system/org.nixos.rosetta-builderd

# Stop the Rosetta builder VM now instead of waiting for its idle timeout.
[group('rosetta-builder')]
rosetta-builder-stop:
    sudo launchctl kill SIGTERM system/org.nixos.rosetta-builderd

# Restart the Rosetta builder VM.
[group('rosetta-builder')]
rosetta-builder-restart:
    sudo launchctl kickstart -k system/org.nixos.rosetta-builderd

# Delete the Rosetta builder VM; the next start recreates it with new SSH keys.
[group('rosetta-builder')]
rosetta-builder-reset: rosetta-builder-stop
    sudo rm -rf /var/lib/rosetta-builder/.lima/rosetta-builder-vm

# Show whether the Rosetta builder VM is running.
[group('rosetta-builder')]
rosetta-builder-status:
    launchctl print system/org.nixos.rosetta-builderd | grep -E '^[[:space:]](state|pid) ='

# Clear the user's Go build cache.
[group('cleanup')]
clean-go-cache:
    GOCACHE="$HOME/Library/Caches/go-build" go clean -cache

# Delete all local Time Machine snapshots on every disk.
[group('cleanup')]
clean-tm-snapshots:
    #!/usr/bin/env bash
    set -euo pipefail
    tmutil listlocalsnapshotdates |
      { grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}$' || true; } |
      while read -r date; do
        sudo tmutil deletelocalsnapshots "$date"
      done

# Start the agent VM, creating it on first use (docs/agents/agent-vm.md).
[group('agent-vm')]
agent-vm-start:
    sudo launchctl kickstart system/org.nixos.agent-vm

# Shut the agent VM down; its disk is kept.
[group('agent-vm')]
agent-vm-stop:
    agent-vm-limactl stop agent

# Restart the agent VM.
[group('agent-vm')]
agent-vm-restart: agent-vm-stop agent-vm-start

# Delete the agent VM and its disk; the next start creates a fresh one.
[group('agent-vm')]
agent-vm-destroy:
    #!/usr/bin/env bash
    set -euo pipefail
    # Setup gives the next VM the same host keys and tailnet node.
    nix/scripts/agent-vm-identity.sh save ||
      echo "The VM did not answer; keeping the identity saved earlier, if any." >&2
    agent-vm-limactl delete --force agent
    rm -f ~/.ssh/known_hosts.agent-vm
    # The service exits once its instance is gone. launchd ignores a start
    # that arrives before then, so wait here for the benefit of the next one.
    for _ in {1..30}; do
      state=$(launchctl print system/org.nixos.agent-vm)
      grep -q $'^\tstate = running' <<<"$state" || exit 0
      sleep 1
    done
    echo "The agent VM service is still running after 30 seconds." >&2
    exit 1

# Wait until the started VM has finished first boot and the proxy tunnel is up.
[group('agent-vm')]
agent-vm-wait:
    nix/scripts/agent-vm-wait.sh

# Give the VM back the SSH host keys and tailnet node saved from the previous one.
[private]
agent-vm-restore-identity:
    nix/scripts/agent-vm-identity.sh restore

# Bring a new VM to a working state: start, restore its identity, apply the guest config, grant proxy services, check the fence, hand T3 Code and Rex to their services.
[group('agent-vm')]
agent-vm-setup services=agent_vm_services: require-host agent-vm-start agent-vm-wait agent-vm-restore-identity agent-vm-apply (agent-vm-proxy services) agent-vm-check agent-vm-t3-service agent-vm-rex-restart
    nix/scripts/agent-vm-identity.sh save
    nix/scripts/agent-vm-t3-pair.sh --once

# Delete the agent VM and set up a fresh one.
[group('agent-vm')]
agent-vm-recreate services=agent_vm_services: agent-vm-destroy (agent-vm-setup services)

# Build this checkout's guest configuration inside the VM and activate it.
[group('agent-vm')]
agent-vm-apply: require-host
    #!/usr/bin/env bash
    set -euo pipefail
    drv=$(nix eval --raw \
      '.#homeConfigurations.agent-vm.activationPackage.drvPath' {{ host_flags }})
    nix copy --derivation --to ssh-ng://agent-vm "$drv"
    out=$(ssh agent-vm nix build --no-link --print-out-paths "$drv^out")
    ssh agent-vm HOME_MANAGER_BACKUP_EXT=before-nix "$out/activate"

# Grant the VM credential proxy services and give it a new token and the CA.
[group('agent-vm')]
agent-vm-proxy services=agent_vm_services:
    nix/scripts/agent-vm-proxy.sh {{ quote(services) }}

# Start the Mac's credential proxy admin UI; it comes from the activated system.
[group('agent-vm')]
agent-vm-proxy-ui:
    agent-vm-proxy-ui

# Verify from inside the VM that the Mac and private networks are unreachable.
[group('agent-vm')]
agent-vm-check:
    nix/scripts/agent-vm-check.sh

# Enrol the VM as the tagged tailnet node agent-vm; reads a one-time key from stdin.
[group('agent-vm')]
agent-vm-tailnet-enrol:
    nix/scripts/agent-vm-tailnet-enrol.sh
    nix/scripts/agent-vm-identity.sh save

# Restart the VM's T3 Code server on the newest runtime, taking over from the desktop app's.
[group('agent-vm')]
agent-vm-t3-restart: agent-vm-t3-service
    nix/scripts/agent-vm-t3-pair.sh --once

# The restart alone, so setup can show the pairing code as its last output.
[private]
agent-vm-t3-service:
    nix/scripts/agent-vm-t3-restart.sh

# Show a pairing code for a phone or other device to join the VM's T3 Code; needed again after a recreate.
[group('agent-vm')]
agent-vm-t3-pair label="iphone":
    nix/scripts/agent-vm-t3-pair.sh {{ quote(label) }}

# Hand Rex in the VM over to its service when a server the Mac app started holds the socket.
[group('agent-vm')]
agent-vm-rex-restart:
    nix/scripts/agent-vm-rex-restart.sh

# Check global agent settings, using this checkout's validator even before a switch.
[group('agents')]
validate-agent-config *args:
    nix run '.#validate-agent-config' {{ fixture_flags }} -- {{ args }}

# Reset global agent tools (also runs automatically during switch).
[group('agents')]
cleanup-agent-config *args:
    cleanup-agent-config {{ args }}
    just validate-agent-config

# Update ville-skills and its plugins in Claude Code and Codex.
# Claude Code applies its settings' env, which points Git at the agents'
# Forgejo login. Pull its marketplace checkout with your own login instead.
[group('agents')]
update-agent-plugins:
    git -C "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/marketplaces/ville-skills" pull --ff-only
    claude plugin update --scope user dev-workflow@ville-skills
    claude plugin update --scope user workstation@ville-skills
    codex plugin marketplace upgrade ville-skills
