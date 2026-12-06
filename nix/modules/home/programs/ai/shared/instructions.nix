# Renders the shared agent instructions for the clients that read them.
#
# The private host input supplies the model and effort table as plain
# Markdown. Everything else stays repository text.
{ agentModelsMarkdown }:
let
  template = builtins.readFile ./instructions.md;
  marker = "<!-- agent-models -->";
in
{
  # The clients' `context` options take inline content, so every client gets
  # the same rendered string. A generated store path cannot serve here,
  # because Claude and Codex only read files from values of the path type.
  text =
    if agentModelsMarkdown == null then
      throw ''
        agent instructions: the private host input does not define `agentModelsMarkdown`.
        Add the model and effort table from docs/agents/config.md to the host
        file, then switch again.''
    else
      builtins.replaceStrings [ marker ] [ agentModelsMarkdown ] template;
}
