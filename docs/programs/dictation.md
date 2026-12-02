# Dictation

Nix installs Wispr Flow (cloud, account required), Handy (local models), and
the direct-download version of Spokenly (local or cloud models).
Hold **Globe (Fn)** to dictate with Wispr Flow. For Handy, hold **§**
(left of `1` on the Finnish keyboard) to talk, or tap it to start and
tap it again to stop.

## First run

1. **Handy**: quit it before applying, because it keeps its settings in memory.
   Activation sets the Transcribe shortcut to § in
   `~/Library/Application Support/com.pais.handy/settings_store.json`. In
   onboarding, download a model (Parakeet V3 is fast on Apple silicon) and
   grant Microphone and Accessibility.
2. **Wispr Flow**: sign in and grant Microphone and Accessibility. Its
   shortcuts are saved per device. In Settings → General → Shortcuts → Change,
   check that **Push to talk** is set to **Globe (Fn)**.
3. **Spokenly**: grant Microphone and Accessibility, then select **Parakeet
   Ultra** under **AI Models → Local Models** for offline English dictation.
   Choose a recording shortcut that differs from the ones above. On Apple
   silicon with macOS 15 or later, enable **Local Model Cleanup** under
   **Settings → Transcript** to remove filler words and apply spoken corrections.
4. Turn on **Launch at login** in each app if you want it.

Handy's § shortcut stops working while macOS Secure Input is active.

## Import development vocabulary

The [development vocabulary CSV](dictation/development-vocabulary.csv) is a
starter list of common development terms and names used in this repo. It has
one term per line and no header. The
[Spokenly replacement list](dictation/spokenly-replacements.tsv) pairs likely
transcriptions in the first column with the spelling you want in the second.
Keep the rules that match mistakes you actually see. A broad rule such as
`cloud` → `Claude` would also change “cloud storage.”

### Wispr Flow

On Mac, open **Dictionary → Personal → Import** and select
`development-vocabulary.csv`. Review the preview and confirm. Personal
dictionary entries sync to the iPhone app when signed in to the same account.
[Bulk import guide](https://docs.wisprflow.ai/articles/8955301725-how-do-i-bulk-import-for-dictionary-and-snippets) ·
[Dictionary sync](https://docs.wisprflow.ai/articles/4052411709-teach-flow-your-words-with-the-dictionary)

### Handy

Add a few terms under **Settings → Advanced → Custom Words**, or bulk-add the
list by merging it into the settings file. Quit Handy first, then run this from
the repository root. It makes a backup and skips terms already present,
ignoring case. Reopen Handy and check **Custom Words**.
[Handy maintainer's bulk import guidance](https://github.com/cjpais/Handy/discussions/1988)

```sh
(
  set -eu
  umask 077
  handy_settings="$HOME/Library/Application Support/com.pais.handy/settings_store.json"
  handy_temp=$(mktemp "$handy_settings.tmp.XXXXXX")
  trap 'rm -f "$handy_temp"' EXIT

  jq -e --rawfile vocabulary docs/programs/dictation/development-vocabulary.csv '
    if (.settings | type) != "object" then error("Missing Handy settings object") else . end
    | .settings.custom_words |= (
        reduce ($vocabulary | split("\n")[] | select(length > 0)) as $term
          (. // [];
           if any(.[]; ascii_downcase == ($term | ascii_downcase))
           then . else . + [$term] end)
      )
  ' "$handy_settings" > "$handy_temp"
  handy_backup=$(mktemp "$handy_settings.backup.XXXXXX")
  cp "$handy_settings" "$handy_backup"
  mv "$handy_temp" "$handy_settings"
  printf 'Backup saved to %s\n' "$handy_backup"
)
```

### Spokenly

With a local model such as Cohere or Parakeet, use **Settings → Word
Replacements**. Add the pairs you want from the TSV. The replacement applies
after speech recognition. Spokenly's custom recognition dictionaries are
available for supported cloud models.
[Word Replacements](https://spokenly.app/docs/word-replacements) ·
[Cloud dictionaries](https://spokenly.app/docs/custom-dictionary)

The Mac editor imports and exports Spokenly's own JSON format. To bulk-add
the TSV instead, enable **Install CLI** under **Settings → Privacy & Updates**
in the direct-download Mac app. Review any existing rules, keep Spokenly
running, and run this once from the repository root.
[Spokenly CLI](https://spokenly.app/docs/macos/cli) ·
[Mac JSON import](https://spokenly.app/releases/macos#2.23.3)

```sh
(
  set -eu
  tab=$(printf '\t')
  while IFS="$tab" read -r original replacement; do
    spokenly replacements add "$original" "$replacement"
  done < docs/programs/dictation/spokenly-replacements.tsv
)
```

On iPhone, add the pairs you need in **Word Replacements**. With Local+ or
Pro, **Settings → Sync Settings** can carry the rules over from your Mac.
[Spokenly settings sync](https://spokenly.app/docs/sync)
