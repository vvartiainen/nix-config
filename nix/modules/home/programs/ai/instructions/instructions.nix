{ agentModelsMarkdown }:
{
  text =
    if agentModelsMarkdown == null then
      throw ''
        agent instructions: the private host input does not define `agentModelsMarkdown`.
        Add the model and effort table from docs/design/host-data.md to the host
        file, then switch again.''
    else
      builtins.replaceStrings [ "<!-- agent-models -->" ] [ agentModelsMarkdown ] (
        builtins.readFile ./instructions.md
      );
}
