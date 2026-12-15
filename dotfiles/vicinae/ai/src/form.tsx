import { Action, ActionPanel, Form, useNavigation } from "@vicinae/api";
import { useState } from "react";
import { readClipboard, type Conversation, type Mode } from "./chat.mjs";
import { Answer } from "./answer";

const providers = {
  DeepSeek: ["deepseek-flash", "deepseek-v4-pro"],
  Claude: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2", "haiku"],
  Codex: ["gpt-6.2-sol", "gpt-6.3-astra"],
};

const titles: Record<Mode, string> = {
  ask: "Ask AI",
  summarize: "Summarize Clipboard",
  clipboard: "Ask About Clipboard",
};

export function AIForm({ mode }: { mode: Mode }) {
  const { push } = useNavigation();
  const [error, setError] = useState<string>();
  const [clipboardError, setClipboardError] = useState<string>();
  const needsQuestion = mode !== "summarize";
  const needsClipboard = mode !== "ask";

  function submit(values: Form.Values) {
    const question = needsQuestion ? String(values.question ?? "").trim() : "";
    if (needsQuestion && !question) {
      setError("Enter a question.");
      return false;
    }
    const selection = String(values.model);
    const open = (source: string) => {
      const conversation: Conversation = { mode, selection, source, turns: [] };
      push(<Answer conversation={conversation} question={question} />);
    };
    setClipboardError(undefined);
    if (!needsClipboard) {
      open("");
      return false;
    }
    // Reading the clipboard is async; keep the form open until it resolves.
    readClipboard()
      .then((text) => {
        // Send the text as copied; indentation matters for code and logs.
        if (text.trim()) open(text);
        else setClipboardError("Copy some text first.");
      })
      .catch((failure) => {
        setClipboardError(failure instanceof Error ? failure.message : String(failure));
      });
    return false;
  }

  return (
    <Form
      enableDrafts={false}
      actions={
        <ActionPanel>
          <Action.SubmitForm title={titles[mode]} onSubmit={submit} />
        </ActionPanel>
      }
    >
      {needsQuestion && (
        <Form.TextField
          id="question"
          title="Question"
          autoFocus
          error={error}
          placeholder={
            mode === "ask"
              ? "What would you like to know?"
              : "Explain, review or translate the copied text…"
          }
          onChange={() => setError(undefined)}
        />
      )}
      {needsClipboard && (
        <Form.Description text="Submitting sends the current clipboard text to the selected provider." />
      )}
      {clipboardError && <Form.Description title="Clipboard" text={clipboardError} />}
      <Form.Dropdown
        id="model"
        title="Model"
        defaultValue="deepseek"
        filtering
        storeValue
        onChange={() => setClipboardError(undefined)}
      >
        {Object.entries(providers).flatMap(([provider, models]) =>
          ["", ...models].map((model) => {
            const value = [provider.toLowerCase(), model].filter(Boolean).join("/");
            return (
              <Form.Dropdown.Item
                key={value}
                value={value}
                title={provider + " · " + (model || "CLI default")}
              />
            );
          }),
        )}
      </Form.Dropdown>
    </Form>
  );
}
