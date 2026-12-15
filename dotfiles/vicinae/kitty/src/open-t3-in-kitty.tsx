import {
  Action,
  ActionPanel,
  closeMainWindow,
  Icon,
  List,
  PopToRootType,
  showToast,
  Toast,
} from "@vicinae/api";
import { useEffect, useState } from "react";
import { loadThreads, openKitty, type Worktree } from "./threads.mjs";

async function open(path: string) {
  try {
    await openKitty(path);
    await closeMainWindow({ popToRootType: PopToRootType.Immediate });
  } catch (error) {
    await showToast({
      style: Toast.Style.Failure,
      title: "Could not open Kitty",
      message: String(error),
    });
  }
}

export default function Picker() {
  const [threads, setThreads] = useState<Worktree[]>([]);
  const [project, setProject] = useState("");
  const [loading, setLoading] = useState(true);
  const [failure, setFailure] = useState("");
  const [revision, setRevision] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    function failed(source: string, error: unknown) {
      if (!signal.aborted) setFailure(source + ": " + String(error));
    }
    loadThreads(
      signal,
      (thread) => {
        if (!signal.aborted) setThreads((current) => [...current, thread]);
      },
      failed,
    )
      .catch((error) => failed("T3 Code", error))
      .finally(() => {
        if (!signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [revision]);

  const projects = [...new Set(threads.map((thread) => thread.project))].sort();
  const matches = threads
    .filter((thread) => !project || thread.project === project)
    .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
  const refresh = (
    <Action
      title="Refresh Threads"
      icon={Icon.ArrowClockwise}
      onAction={() => {
        setProject("");
        setLoading(true);
        setThreads([]);
        setFailure("");
        setRevision((n) => n + 1);
      }}
    />
  );

  return (
    <List
      isLoading={loading}
      searchBarPlaceholder="Search threads, projects or branches…"
      searchBarAccessory={
        <List.Dropdown tooltip="Filter by project" value={project} onChange={setProject} filtering>
          <List.Dropdown.Item title="All projects" value="" />
          {projects.map((name) => (
            <List.Dropdown.Item key={name} title={name} value={name} />
          ))}
        </List.Dropdown>
      }
      actions={<ActionPanel>{refresh}</ActionPanel>}
    >
      <List.EmptyView
        icon={Icon.Terminal}
        title={loading ? "Loading T3 threads…" : "No matching worktrees"}
        description={
          loading ? undefined : "Only unsettled threads with local T3 worktrees appear here."
        }
      />
      {matches.map((thread) => (
        <List.Item
          key={thread.threadId}
          id={thread.threadId}
          title={thread.title}
          subtitle={thread.project}
          keywords={[thread.project, thread.branch ?? "", thread.path]}
          icon={Icon.Terminal}
          accessories={[
            { text: thread.branch ?? "Detached", tooltip: thread.path },
            { tag: thread.waitingForInput ? "Needs input" : thread.status },
          ]}
          actions={
            <ActionPanel>
              <Action
                title="Open in Kitty"
                icon={Icon.Terminal}
                onAction={() => open(thread.path)}
              />
              <Action.CopyToClipboard title="Copy Worktree Path" content={thread.path} />
              {refresh}
            </ActionPanel>
          }
        />
      ))}
      {failure && (
        <List.Item
          icon={Icon.Warning}
          title="Could not load some threads"
          subtitle={failure}
          actions={<ActionPanel>{refresh}</ActionPanel>}
        />
      )}
    </List>
  );
}
