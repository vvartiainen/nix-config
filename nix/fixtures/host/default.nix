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
}
