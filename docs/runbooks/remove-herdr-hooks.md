# Remove existing Herdr hooks

Before switching to a generation that removes Herdr, close the agent CLIs
and run this while the old generation still provides `herdr`:

```sh
for agent in claude codex copilot pi; do
  herdr integration uninstall "$agent"
done
```

The uninstall commands remove Herdr's own hooks and Pi extension from the
writable agent configs.
