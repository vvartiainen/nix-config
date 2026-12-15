import { Action, ActionPanel, Detail, Form, useNavigation } from "@vicinae/api";
import { execFile } from "node:child_process";
import { homedir } from "node:os";
import { join } from "node:path";
import { useEffect, useState } from "react";

const providers = {
  DeepSeek: ["deepseek-flash", "deepseek-v4-pro"],
  Claude: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2", "haiku"],
  Codex: ["gpt-6.2-sol", "gpt-6.3-astra"],
};

type Mode = "ask" | "summarize";
type Request = { mode: Mode; selection: string; question: string };

function Answer({ mode, selection, question }: Request) {
  const [answer, setAnswer] = useState("");
  const [error, setError] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    const helper = join(homedir(), ".local/libexec/vicinae-ai.sh");
    const child = execFile("/bin/sh", [helper, mode, selection], {
      signal: controller.signal,
      timeout: 180_000,
    }, (failure, stdout, stderr) => {
      if (controller.signal.aborted) return;
      if (failure) setError(stderr.trim() || stdout.trim() || failure.message);
      else if (!stdout.trim()) setError("The provider returned an empty answer.");
      else setAnswer(stdout);
    });
    child.stdin?.on("error", (e: NodeJS.ErrnoException) => {
      // Early exits report their own diagnostics through execFile.
      if (e.code !== "EPIPE" && !controller.signal.aborted) setError(e.message);
    });
    child.stdin?.end(question);
    return () => controller.abort();
  }, [mode, selection, question]);

  return (
    <Detail
      navigationTitle={selection}
      isLoading={!answer && !error}
      markdown={error ? "## Request failed\n\n" + error : answer || "Waiting for a response…"}
      actions={answer ? (
        <ActionPanel><Action.CopyToClipboard title="Copy Answer" content={answer} /></ActionPanel>
      ) : undefined}
    />
  );
}

export function AIForm({ mode }: { mode: Mode }) {
  const { push } = useNavigation();
  const [error, setError] = useState<string>();
  const ask = mode === "ask";

  function submit(values: Form.Values) {
    const question = String(values.question ?? "");
    if (ask && !question.trim()) {
      setError("Enter a question.");
      return false;
    }
    push(<Answer mode={mode} selection={String(values.model)} question={question} />);
  }

  return (
    <Form
      enableDrafts={false}
      actions={
        <ActionPanel>
          <Action.SubmitForm title={ask ? "Ask AI" : "Summarize Clipboard"} onSubmit={submit} />
        </ActionPanel>
      }
    >
      {ask ? (
        <Form.TextField id="question" title="Question" autoFocus error={error}
          placeholder="What would you like to know?" onChange={() => setError(undefined)} />
      ) : (
        <Form.Description text="Submitting sends the current clipboard text to the selected provider." />
      )}
      <Form.Dropdown id="model" title="Model" defaultValue="deepseek" filtering storeValue>
        {Object.entries(providers).flatMap(([provider, models]) =>
          ["", ...models].map(model => {
            const value = [provider.toLowerCase(), model].filter(Boolean).join("/");
            return <Form.Dropdown.Item key={value} value={value}
              title={provider + " · " + (model || "CLI default")} />;
          })
        )}
      </Form.Dropdown>
    </Form>
  );
}
