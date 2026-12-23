# ClaudeSnap

A small macOS menu bar app for sending screenshots and prompts to Claude Code,
modelled on Claude's own quick-entry box.

| Key | Action |
| --- | --- |
| **⌘⇧Space** | Open the composer (bottom center); press again to close it |
| **Click and drag** anywhere | Dims the screen and selects a region; it is attached as a screenshot |
| **Click** elsewhere | Closes the bar (draft kept); the click still reaches that app |
| **Click a thumbnail** | Shows the screenshot large; click it or press Esc to close |
| **Return** | Send |
| **⌘Return** (or ⇧Return) | New line |
| **⌘C** | Clears the text and screenshots (copies instead when text is selected) |
| **⌘T** | Toggle "start in a new git worktree" |
| **⌘E** / **⌘⇧E** | Next / previous environment |
| **Esc** | Close without sending |

While the composer is open, every drag adds another screenshot (remove one
with its ✕). The screen only dims during the drag, and the region is captured
live when you let go. Your draft (text, screenshots, toggles) is kept when you
close the composer and is cleared only after a send. ClaudeSnap never
activates itself: the composer is a non-activating panel (like Spotlight), and
sending starts the session in Claude Desktop's Code tab in the background
(Claude Desktop is not brought forward), so focus stays on the app you were in. `claudesnap://snap` also opens the composer, which is handy for
Raycast or Alfred.

### Permissions (granted once)

- **Screen Recording**: to capture the selected region.
- **Accessibility**: so a drag is swallowed (the app below never sees it)
  while a plain click is replayed to it, and to drive Claude Desktop when
  sending. Without it, drags still make screenshots but the app below sees
  them too, and sending to Claude Desktop fails with a message.

## Environments

An environment is a folder to send to. ClaudeSnap finds them by itself: every
time the composer opens it reads the folders your Claude Desktop Code sessions
were started in (from `~/Library/Application Support/Claude/claude-code-sessions/`),
most recently used first, the same list Claude Desktop shows in its Folder
menu. Worktrees count as their repository, and folders that no longer exist
are skipped. The environments saved in Claude Desktop's environment picker
come first, including SSH ones: for those, ClaudeSnap copies the screenshots
to `~/.claudesnap/snaps/` on the host (with `ssh`/`scp`, so the host needs
key-based login) and the prompt points there. **⌘E** / **⌘⇧E** step through
them; the last one you sent to is selected next time.

Extra environments, and the other settings, live in
`~/Library/Application Support/ClaudeSnap/config.json` (menu bar icon › Edit Config…,
then Reload Config). Environments listed there come first; set
`detectClaudeDesktopFolders` to `false` to use only those.

```json
{
  "hotkey": "cmd+shift+space",
  "claudeCommand": "claude",
  "shell": "/bin/zsh",
  "worktreeByDefault": false,
  "detectClaudeDesktopFolders": true,
  "environments": [
    { "name": "Scratch", "kind": "desktop", "folder": "~/code/scratch" },
    { "name": "Devbox", "folder": "/home/me/repo", "claudeEnvironment": "devbox", "sshHost": "me@devbox" }
  ]
}
```

- **`desktop`** (the default) starts a new session in Claude Desktop's Code
  tab and sends it. ClaudeSnap drives it through Accessibility without
  bringing it forward: it presses **New** (starting Claude Desktop if needed,
  and retrying for up to 3 minutes while it restarts for an update),
  picks `claudeEnvironment` by its name in Claude Desktop's environment list
  if set, else `folder` (from the Recent folders list, else the Folder menu,
  else its search field), sets **Worktree** to match
  **⌘T** (Claude Desktop only lets you change it for an SSH environment in that
  environment's settings, so there ClaudeSnap changes the saved choice if it
  differs, which also applies to sessions you start by hand), fills in the prompt and presses **Send**, checking each step. It
  only ever writes into the empty prompt of a brand-new session, never into
  an existing conversation. `folder` must be one Claude Desktop can find in
  its Folder menu (start one session there from Claude Desktop once). If a step fails, the reason is shown in the bar and your
  draft stays, and Claude Desktop's accessibility tree is saved to
  `~/Library/Logs/ClaudeSnap/claude-ax-failure.txt` next to the send log.
  `sshHost` (with `claudeEnvironment`) copies the screenshots to that host first. The prompt lists the screenshot paths, which Claude reads.
- **`terminal`** starts a background Claude Code CLI session in `folder`
  instead (`claude --bg [-w] -n "ClaudeSnap: <first line>" --add-dir <snap folder> -- "<prompt>"`),
  through your interactive login shell. It uses the CLI's own login and
  folder trust, and the session shows up in `claude agents`, not in Claude
  Desktop.

Each snap's screenshots, prompt and launch script are kept in
`~/Library/Application Support/ClaudeSnap/Snaps/<timestamp>/`.

## Building

Requirements: macOS 14+, Xcode 16+ (Swift 6).

```bash
scripts/setup-signing-keychain.sh   # once: local code-signing identity
scripts/build-app.sh                # build + sign build/ClaudeSnap.app
scripts/build-app.sh --install      # ...and copy to ~/Applications
swift test                          # unit tests for ClaudeSnapCore
```

### Why a local signing keychain?

Screen Recording permission is tied to the app's code signature. An ad-hoc
signature changes on every build, so macOS would ask again after each
rebuild. `setup-signing-keychain.sh` creates a self-signed "ClaudeSnap Local
Dev" code-signing certificate in a project-only keychain under `.signing/`
(git-ignored, random password, never added to your keychain list
permanently). `build-app.sh` signs every build with it, so the designated
requirement (`identifier … and certificate root = H"…"`) stays the same, and
you grant Screen Recording **once**.

### Testing

`swift test` covers the logic: key bindings, click vs. drag, geometry,
config and launch commands. The UI is checked by hand with
[MANUAL_TESTS.md](MANUAL_TESTS.md). Launch with
`open --env CLAUDESNAP_DRY_RUN=1 build/ClaudeSnap.app` to try sending
without starting Claude.

## Licence

Licensed under the EUPL-1.2. See [LICENSE](LICENSE).
