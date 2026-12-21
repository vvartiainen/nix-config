# Synthetic host data for agent evaluation and builds. Never activate it.
{
  userName = "agent";
  hostName = "agent-fixture";
  # Used for generated dotfile links; this path does not need to exist.
  repoRoot = "/Users/agent/prog/nix-config";
  nestedVirtualization = false;
  agentHub = true;
  agentModelsMarkdown = ''
    | Role | Provider | Model ID | Effort |
    | --- | --- | --- | --- |
    | Research and mapping | Pi | `opencode-go/deepseek-v4.1-flash` | High |
    | Routine implementation | Pi | `opencode-go/deepseek-v4.1-flash` | High |
    | Routine implementation (alternative) | Antigravity | `gemini-helium` | High |
    | UI implementation | Codex | `gpt-6.3-astra` | Low |
    | UI implementation (alternative) | Claude | `claude-opus-5-6` | High |
    | Complex implementation | Claude | `claude-opus-5-6` | High |
    | Complex implementation (alternative) | Antigravity | `gemini-4-neon` | Medium |

  '';
  homeModules = [
    {
      # Evaluates 1Password signing and agent.toml. The private half of this
      # key was discarded when it was generated.
      programs.onepassword = {
        signingKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIkoc19e0snmF+frEBHm+4xJ6TnRYFy2oEswawCHd0ci";
        sshAgent.keys = [
          {
            item = "Fixture signing key";
            vault = "Fixture";
          }
          { vault = "Fixture"; }
        ];
      };
    }
  ];
}
