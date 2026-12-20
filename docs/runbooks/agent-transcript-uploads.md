# Set up agent transcript uploads

1. Create an upload key with an empty passphrase or make the key available to
   launchd through an SSH agent.

   ```sh
   ssh-keygen -t ed25519 -f ~/.ssh/agent-transcripts -C transcripts@mac
   ```

2. In the homelab checkout, add the public key to `agent_transcript_machines`
   in `incus/agentsview.tf` and deploy it following its AgentsView guide.
3. Connect from home or over Tailscale to accept the server's host key. The
   server refuses shell access.

   ```sh
   /usr/bin/ssh -p 2223 -o IdentitiesOnly=yes -i ~/.ssh/agent-transcripts \
     upload@history.example.internal
   ```

4. Run `just switch` in the nix-config checkout with
   `~/.config/agent-transcripts/upload-host` still absent. The upload job runs
   when loaded and skips uploads until that file exists.

5. Unload the job before setting the hostname so you can preview the upload.
   Replace `history.example.internal` with the host you verified in step 3.

   ```sh
   launchctl bootout "gui/$(id -u)/org.nix-community.home.agent-transcripts-upload" &&
     mkdir -p ~/.config/agent-transcripts &&
     printf '%s\n' 'history.example.internal' > ~/.config/agent-transcripts/upload-host &&
     agent-transcripts-upload --dry-run
   ```

   An unreachable server is skipped silently. Check the connection if you
   expect files and the preview is empty.

6. Load the job to upload now and resume hourly uploads.

   ```sh
   launchctl bootstrap "gui/$(id -u)" \
     "$HOME/Library/LaunchAgents/org.nix-community.home.agent-transcripts-upload.plist"
   ```

Check the machine's sessions in AgentsView. See
[session history](../agents/sessions.md#session-history) for logs.
