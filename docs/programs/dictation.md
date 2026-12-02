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
