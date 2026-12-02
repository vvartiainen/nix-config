# Dictation

Nix installs Wispr Flow (cloud, account required) and Handy (local models).
Each has its own key: **F5** for Wispr Flow and **§** (left of `1` on the
Finnish keyboard) for Handy. Hold the key to talk, or tap it to start and
tap it again to stop. These are global shortcuts, so F5 no longer reloads
in browsers. F7 stays Kitty's prefix.

Wispr Flow uses F5 in function-key mode (the declared default) and Fn+F5
in media-key mode.

## First run

1. **Handy**: quit it before applying, because it keeps its settings in memory.
   Activation sets the Transcribe shortcut to § in
   `~/Library/Application Support/com.pais.handy/settings_store.json`. In
   onboarding, download a model (Parakeet V3 is fast on Apple silicon) and
   grant Microphone and Accessibility.
2. **Wispr Flow**: sign in and grant Microphone and Accessibility. Its
   shortcuts are not in a file, so set them in the app: Settings → General →
   Shortcuts → **Push to talk** → press F5. If Fn is bound, remove it so
   Fn keeps opening Emoji.
3. Turn on **Launch at login** in each app if you want it.

Shortcut keys stop working while an app with Secure Keyboard Entry, such
as a password field in 1Password, has focus.
