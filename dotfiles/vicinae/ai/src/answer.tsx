import { Action, ActionPanel, Detail, Form, useNavigation } from "@vicinae/api";
import { useEffect, useState } from "react";
import { buildPrompt, streamAnswer, type Conversation, type Mode } from "./chat.mjs";

function label(mode: Mode, question: string) {
  if (question.trim()) return question.trim();
  return mode === "summarize" ? "Summarize clipboard" : "Question";
}

function failureMessage(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

export function Answer({
  conversation,
  question,
}: {
  conversation: Conversation;
  question: string;
}) {
  const { push } = useNavigation();
  const [answer, setAnswer] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    streamAnswer({
      selection: conversation.selection,
      prompt: buildPrompt(conversation, question),
      signal,
      onText: (text) => {
        if (!signal.aborted) setAnswer(text);
      },
    })
      .then((final) => {
        if (signal.aborted) return;
        setAnswer(final);
        setLoading(false);
      })
      .catch((failure) => {
        if (signal.aborted) return;
        setError(failureMessage(failure));
        setLoading(false);
      });
    return () => controller.abort();
  }, [conversation, question]);

  const transcript = conversation.turns.map(
    (turn) => `### ${label(conversation.mode, turn.question)}\n\n${turn.answer}`,
  );
  const body = answer || (loading ? "Waiting for a response…" : "");
  if (body) transcript.push(`### ${label(conversation.mode, question)}\n\n${body}`);
  if (error) transcript.push(`## Request failed\n\n${error}`);

  const completed = !loading && !error && answer.trim() !== "";
  const actions =
    completed || answer.trim() ? (
      <ActionPanel>
        {completed && (
          <Action
            title="Ask Follow-up"
            shortcut={{ modifiers: ["cmd"], key: "f" }}
            onAction={() =>
              push(
                <FollowUpForm
                  conversation={{
                    ...conversation,
                    turns: [...conversation.turns, { question, answer }],
                  }}
                />,
              )
            }
          />
        )}
        {answer.trim() && (
          <Action.CopyToClipboard
            title="Copy Answer"
            content={answer}
            shortcut={{ modifiers: ["cmd", "shift"], key: "c" }}
          />
        )}
      </ActionPanel>
    ) : undefined;

  return (
    <Detail
      navigationTitle={conversation.selection}
      isLoading={loading}
      markdown={transcript.join("\n\n---\n\n")}
      actions={actions}
    />
  );
}

function FollowUpForm({ conversation }: { conversation: Conversation }) {
  const { push } = useNavigation();
  const [error, setError] = useState<string>();

  function submit(values: Form.Values) {
    const question = String(values.question ?? "").trim();
    if (!question) {
      setError("Enter a question.");
      return false;
    }
    push(<Answer conversation={conversation} question={question} />);
  }

  return (
    <Form
      enableDrafts={false}
      actions={
        <ActionPanel>
          <Action.SubmitForm title="Ask Follow-up" onSubmit={submit} />
        </ActionPanel>
      }
    >
      <Form.TextField
        id="question"
        title="Follow-up"
        autoFocus
        error={error}
        placeholder="Ask a follow-up question…"
        onChange={() => setError(undefined)}
      />
    </Form>
  );
}
