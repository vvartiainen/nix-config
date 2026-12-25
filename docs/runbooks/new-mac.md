# Set up a new Mac

## Prerequisites

- macOS on Apple Silicon
- Xcode installed at `/Applications/Xcode.app`
- Homebrew and `just` (`brew install just`)
- Mac App Store sign-in for the apps installed during activation

Select Xcode, accept its license, and install Rosetta.

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
softwareupdate --install-rosetta --agree-to-license
```

## Installation

1. Install Nix with flakes support:

   ```sh
   sh <(curl -L https://nixos.org/nix/install)
   ```

2. Restart your shell and verify Nix:

   ```sh
   nix --version
   ```

   Enable `nix-command flakes` in the system Nix configuration before
   bootstrapping if needed.

3. Clone this repository and `cd` into it.

4. Generate the [host file](../design/host-data.md), then add the
   [model and effort table](../agents/config.md#model-and-effort-policy).

   ```sh
   just init-host <HOSTNAME>
   ```

5. If Nix already has a working `aarch64-linux` builder with the `kvm` feature,
   run `just bootstrap <HOSTNAME>`. On a fresh Mac without a builder, follow
   [Bootstrap the Linux builders](../programs/linux-builders.md#bootstrap-the-linux-builders)
   to activate in two stages.

## After the first activation

- Follow the first steps for the [smaller apps](../programs/apps.md).
- Install the mise runtimes with `mise -C ~ install`.
- Install the 1Password app and follow its
  [manual steps](../programs/1password.md#manual-steps).
- For tmux, [install TPM](../programs/terminal.md#tmux).
- Grant Accessibility to `/opt/yabai/bin/yabai` and `/Applications/skhd.app` in
  System Settings → Privacy & Security. Grant skhd Input Monitoring if
  requested. On macOS 27.3 and later, yabai needs **System & App Protection
  Override → Override System Protections** instead; access to chosen apps is
  not enough and yabai exits.
- With SIP fully enabled, activation skips yabai's scripting addition and
  Space focus uses synthesized gestures.
- For the [create-Space fallback](../programs/desktop.md#create-spaces),
  allow skhd to control System Events (Privacy & Security → Automation). To
  run `create-space.sh --diagnose` from a terminal, grant the terminal app the
  same Accessibility and Automation access. Do not grant Dock or
  WindowManager.
- Create six Mission Control Spaces before relying on yabai routing. Browsers
  and Slack use Space 1; chat, music and T3 Code use 4; notes apps and Rex use
  5; Mail and Calendar use 6.
- Complete Vicinae's onboarding and grant the permissions it asks for.
- [Select the Rex theme](../programs/rex.md#theme) and follow the
  [remote access setup](../programs/rex.md#remote-access) if needed.
- [Sign in to the agent clients](../agents/config.md#sign-in) and to the
  providers you use in T3 Code. [CodexBar](../agents/sessions.md#quotas) reads
  quotas from Codex and Claude Code.
- Set up [transcript uploads](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-transcripts.md) if the homelab should
  receive this Mac's agent sessions.
- Install the [Apple Intelligence profile](#apple-intelligence-profile).

## Apple Intelligence profile

Open `/etc/apple-intelligence.mobileconfig` and approve it under System
Settings → General → Device Management. It disables Apple Intelligence, Siri,
Mac Analytics, personalized ads and search sharing, and blocks model
downloads. Reinstall after profile changes
and remove the installed profile if you drop its module.
