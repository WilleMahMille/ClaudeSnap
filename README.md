# ClaudeSnap

A small macOS menu bar app for sending screenshots and prompts to Claude Code,
modelled on Claude's own quick-entry box.

| Key | Action |
| --- | --- |
| **⌘⇧Space** | Open the composer (bottom center); press again to close it |
| **Click and drag** anywhere | Dims the screen and selects a region; it is attached as a screenshot |
| **Click** | Goes through to the app below as usual |
| **Return** | Send |
| **⌘Return** (or ⇧Return) | New line |
| **⌘T** | Toggle "start in a new git worktree" |
| **⌘E** / **⌘⇧E** | Next / previous environment |
| **Esc** | Close without sending |

While the composer is open, every drag adds another screenshot (remove one
with its ✕). The screen only dims during the drag, and the region is captured
live when you let go. Your draft (text, screenshots, toggles) is kept when you
close the composer and is cleared only after a send. ClaudeSnap never
activates itself: the composer is a non-activating panel (like Spotlight), and
if Terminal grabs focus when a snap is sent, focus goes back to the app you
were in. `claudesnap://snap` also opens the composer, which is handy for
Raycast or Alfred.

### Permissions (granted once)

- **Screen Recording**: to capture the selected region.
- **Accessibility**: so a drag is swallowed (the app below never sees it)
  while a plain click is replayed to it. Without it, drags still make
  screenshots, but the app below sees the drag too.

## Environments

An environment decides where a snap goes. They are listed in
`~/Library/Application Support/ClaudeSnap/config.json` (menu bar icon › Edit Config…,
then Reload Config):

```json
{
  "hotkey": "cmd+shift+space",
  "claudeCommand": "claude",
  "shell": "/bin/zsh",
  "terminalBundleID": "com.apple.Terminal",
  "worktreeByDefault": false,
  "environments": [
    { "name": "ClaudeSnap", "kind": "terminal", "folder": "~/Documents/Developer/ClaudeSnap" },
    { "name": "Claude Desktop", "kind": "desktop", "folder": "~" }
  ]
}
```

- **`terminal`** opens a new terminal window in `folder` and runs
  `claude [-w] --add-dir <snap folder> -- "<prompt>"`. It goes through your
  interactive login shell, so aliases and PATH from your rc files work. The
  prompt lists the screenshot paths, and `--add-dir` lets Claude read them
  without asking first. **⌘T** adds `-w` (Claude Code's `--worktree`), so
  `folder` must be a git repository for that.
- **`desktop`** opens `claude://code/new?q=…&folder=…` in the Claude desktop
  app. That deep link only opens a prefilled **draft**: you still press send
  there, and it has no worktree option.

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
