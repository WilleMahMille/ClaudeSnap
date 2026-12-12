# Manual tests

Run these after a UI change, on the signed build:

```bash
scripts/build-app.sh && open build/ClaudeSnap.app
```

Start with some other app frontmost (Safari, say) and the Mac unlocked.
Screen Recording and Accessibility should already be granted for ClaudeSnap.
To try sending without starting a real Claude session, launch with
`open --env CLAUDESNAP_DRY_RUN=1 build/ClaudeSnap.app`. Sends then only write
`launch.command` and `prompt.txt` into the snap's folder (menu bar icon ›
Show Snaps Folder).

## 1. Opening

- [ ] **⌘⇧Space** shows the composer at the bottom center of the screen, with no animation or jump.
- [ ] The screen is **not** dimmed.
- [ ] The menu bar still shows the other app's name.
- [ ] Typing goes straight into the composer.

## 2. Mouse

- [ ] A plain **click** on the other app works as usual (a button presses, a link opens), and nothing dims.
- [ ] **Click and drag** dims the screen with an orange outline and a size label. When you let go, a thumbnail of that region appears in the composer.
- [ ] The app under the drag does **not** react (no text selected, no window moved).
- [ ] A second drag adds a second thumbnail, and **✕** removes one.
- [ ] Selecting text inside the composer with the mouse still works.

## 3. Keys

- [ ] **⌘↩** inserts a new line, and **Return** does not.
- [ ] **⌘T** turns the "Worktree" pill orange, and again turns it grey. The label never changes.
- [ ] **⌘E** / **⌘⇧E** step through the environments. The worktree pill is greyed out on "Claude Desktop".
- [ ] **⌘C / ⌘V / ⌘A / ⌘Z** work in the text.

## 4. Draft

- [ ] Type something and add a screenshot, then press **Esc**. **⌘⇧Space** brings back the same text, thumbnails and toggles.
- [ ] Pressing **⌘⇧Space** while the composer is open closes it, and the draft is kept.

## 5. Sending

- [ ] With a Terminal environment, **Return** closes the composer. A Terminal window opens running `claude` in that folder, with the prompt and screenshot paths.
- [ ] Focus stays on (or comes back to) the app you started in.
- [ ] With **Worktree** on, the command includes `-w`, and Claude starts in a new worktree (the folder must be a git repo).
- [ ] With "Claude Desktop", the Claude app opens a new Code draft with the prompt filled in.
- [ ] After a send, **⌘⇧Space** opens an empty composer.

## 6. Permissions and signing

- [ ] After `scripts/build-app.sh` and relaunching, ClaudeSnap does **not** ask for Screen Recording or Accessibility again.
- [ ] `codesign -d -r- build/ClaudeSnap.app` shows `certificate root = H"d79daf1b9d449e2460b5028245684509debcad8e"`.
