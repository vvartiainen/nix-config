# Only development recipes use [script]. Host administration keeps the
# caller's environment, including when bootstrapping or rolling back.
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

# Prepare the pinned tools and verify the hooks installed by Home Manager.
[group('setup')]
[script]
setup:
    hook=$(git rev-parse --path-format=absolute --git-path hooks/pre-commit)
    if [[ $hook != /nix/store/*-nix-config-git-hooks/pre-commit || ! -x $hook ]]; then
      echo "Expected the Home Manager pre-commit hook, found $hook. See docs/maintenance.md." >&2
      exit 1
    fi
    if [[ ! -x /etc/profiles/per-user/$USER/bin/nix-config-check ]]; then
      echo "The Home Manager agent checker is missing. See docs/maintenance.md." >&2
      exit 1
    fi
    echo "Development tools and hooks ready"

# Fast read-only checks; --all includes unchanged files, --format checks style.
[group('validate')]
[script]
[positional-arguments]
lint *args:
    python3 nix/validation/check-repository.py "$@"

# Fast behavior tests with synthetic data.
[group('validate')]
[script]
test-fast:
    python3 -B nix/validation/test-repository.py

# Full behavior checks with pinned schemas, dependencies and synthetic policy.
[group('validate')]
test:
    nix run '.#test-repository' {{ fixture_flags }} -- --full

# Host runtime tests; see maintenance for the synthetic root/plugin prerequisites.
[group('validate')]
test-integration:
    nix run '.#test-repository' {{ fixture_flags }} -- --integration

# Evaluate public modules using synthetic host data, without building/applying.
[group('validate')]
[script]
check-fixture:
    statix check .
    nix eval --raw '.#darwinConfigurations.agent-fixture.system.drvPath' {{ fixture_flags }}
    nix eval --raw '.#homeConfigurations.agent-vm.activationPackage.drvPath' {{ fixture_flags }}

# Build the public fixture without applying it or creating a result symlink.
[group('validate')]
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

# Start the linux-builder VM.
[group('maintenance')]
builder-start:
    sudo launchctl kickstart system/org.nixos.linux-builder

# Stop the linux-builder VM.
[group('maintenance')]
builder-stop:
    sudo launchctl kill SIGTERM system/org.nixos.linux-builder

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

# Delete the agent VM and its disk; the next start creates a fresh one.
[group('agent-vm')]
agent-vm-destroy:
    agent-vm-limactl delete --force agent
    rm -f ~/.ssh/known_hosts.agent-vm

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
agent-vm-proxy services="claude-code,codex":
    nix/scripts/agent-vm-proxy.sh {{ quote(services) }}

# Start the Mac's credential proxy admin UI; it comes from the activated system.
[group('agent-vm')]
agent-vm-proxy-ui:
    agent-vm-proxy-ui

# Verify from inside the VM that the Mac and private networks are unreachable.
[group('agent-vm')]
agent-vm-check:
    nix/scripts/agent-vm-check.sh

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
[group('agents')]
update-agent-plugins:
    claude plugin marketplace update ville-skills
    claude plugin update --scope user dev-workflow@ville-skills
    claude plugin update --scope user workstation@ville-skills
    codex plugin marketplace upgrade ville-skills
