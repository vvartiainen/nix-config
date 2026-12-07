# Synthetic host data for agent evaluation and builds. Never activate it.
{
  userName = "agent";
  hostName = "agent-fixture";
  # Used for generated dotfile links; this path does not need to exist.
  repoRoot = "/Users/agent/prog/nix-config";
  nestedVirtualization = false;
  # On so the tests cover the Agent Hub install.
  agentHub = true;
  # Model and effort table for the generated agent instructions. Fixture
  # values on purpose: the real rows belong to the private host data, and
  # docs/agents/config.md shows their shape.
  agentModelsMarkdown = ''
    | Role | Provider | Model ID | Effort |
    | --- | --- | --- | --- |
    | Primary orchestrator | Fixture Claude | `fixture-opus` | Medium |
    | Alternative orchestrator | Fixture Codex | `fixture-sol` | Medium |
    | Routine implementation | Fixture Pi | `fixture/deepseek` | Default |
    | Specialist implementation | Fixture Claude | `fixture-sonnet` | Medium |
    | Routine independent review | Fixture Codex | `fixture-sol` | Low |
    | Milestone review | Fixture Codex | `fixture-sol` | Medium |
    | Critical review | Fixture Codex | `fixture-sol` | High |
    | End-to-end testing | Fixture Claude | `fixture-sonnet` | Medium |
    | Architecture escalation | Fixture Claude | `fixture-opus` | High |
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
      # Evaluates the agents' SSH identity; this private half was discarded too.
      agentSsh.publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKJSKrsophlvmEP1sn2hR6FvY2EIxod7+wPYPCabjtXy";
    }
  ];
}
