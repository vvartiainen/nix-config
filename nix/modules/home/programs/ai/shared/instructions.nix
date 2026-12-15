{ agentModelsMarkdown }:
let
  template = builtins.readFile ./instructions.md;

  # `environment` describes where the sessions run, as the first bullets of
  # the tools section; `sections` follow the shared ones.
  render =
    {
      environment,
      sections ? "",
    }:
    if agentModelsMarkdown == null then
      throw ''
        agent instructions: the private host input does not define `agentModelsMarkdown`.
        Add the model and effort table from docs/agents/config.md to the host
        file, then switch again.''
    else
      builtins.replaceStrings
        [ "<!-- agent-models -->" "<!-- environment -->\n" ]
        [ agentModelsMarkdown environment ]
        template
      + sections;
in
{
  inherit render;

  # The clients' `context` options take inline content, so every client gets
  # the same rendered string. A generated store path cannot serve here,
  # because Claude and Codex only read files from values of the path type.
  # This is the Mac's; the agent VM renders its own environment.
  text = render {
    environment = builtins.readFile ./instructions-workstation.md;
    sections = "\n" + builtins.readFile ./instructions-mcp.md;
  };
}
