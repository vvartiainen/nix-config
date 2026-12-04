# Dictation

Nix installs Wispr Flow, which uses cloud transcription and requires an
account. Hold **Globe (Fn)** to dictate.

## First run

Sign in and grant Microphone and Accessibility permissions. Shortcuts are
saved per device. In Settings → General → Shortcuts → Change, check that
**Push to talk** is set to **Globe (Fn)**. You can also enable **Launch at login**.

## Development vocabulary

The [development vocabulary CSV](dictation/development-vocabulary.csv) is a
starter list of common development and self-hosting terms used in this repo
and the home lab, including the AI clients and model providers configured
here (Claude Code, Codex, Copilot, DeepSeek, Pi, T3 Code) and common local
and cloud AI tools. It has one term per line and no header.

On Mac, open **Dictionary → Personal → Import** and select
`development-vocabulary.csv`. Review the preview and confirm. Personal
dictionary entries sync to the iPhone app when signed in to the same account.
[Bulk import guide](https://docs.wisprflow.ai/articles/8955301725-how-do-i-bulk-import-for-dictionary-and-snippets) ·
[Dictionary sync](https://docs.wisprflow.ai/articles/4052411709-teach-flow-your-words-with-the-dictionary)

## Command snippets

On Mac, open **Snippets → Personal → Import** and select
[`wispr-flow-snippets.json`](dictation/wispr-flow-snippets.json).
Say “terminal snippet just build” or “terminal snippet just switch” to
insert the corresponding command as plain text. In a terminal at the
repository root, press Enter to run it.

If you imported the earlier “just build” and “just switch” triggers, delete
those entries from Wispr Flow before importing the updated file.
