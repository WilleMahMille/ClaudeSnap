# Manual tests

Run these after a UI change, on the signed build:

```bash
scripts/build-app.sh && open build/ClaudeSnap.app
```

Start with some other app frontmost (Safari, say) and the Mac unlocked.
Screen Recording and Accessibility should already be granted for ClaudeSnap.
To try sending without starting a real Claude session, launch with
`open --env CLAUDESNAP_DRY_RUN=1 build/ClaudeSnap.app`. Sends then only write
`prompt.txt` into the snap's folder (menu bar icon ›
Show Snaps Folder).

## 1. Opening

- [ ] **⌘⇧Space** shows a thin, single-row glass bar at the bottom center of the screen, with no animation or jump.
- [ ] There is no dark square outline around the rounded bar, and its colour does not drift while it is open (including during a drag).
- [ ] The controls read as plain text, and the text field spans the full width with the controls on a line below it: "<environment> ⌘E | Worktree ⌘T" on the left, "Send ↩" on the right at the same size, in soft orange glass (not neon) with slightly rounded corners. It is always enabled; with nothing to send it beeps.
- [ ] The caret is already in the text field.
- [ ] The screen is **not** dimmed.
- [ ] The menu bar still shows the other app's name.
- [ ] Typing goes straight into the composer.

## 2. Mouse

- [ ] A plain **click** outside the bar closes it (the draft is kept), and the click still works in the app you clicked (a button presses, a link opens). Nothing dims.
- [ ] **Click and drag** dims the screen with an orange outline and a size label. When you let go, the selected region lifts off **immediately** (no pause), shrinks and flies into its thumbnail slot while the bar smoothly grows upward to make room.
- [ ] The thumbnail lands exactly in its slot. To check numerically: `/usr/bin/log show --last 2m --predicate 'subsystem == "io.github.willemahmille.claudesnap"' --info | grep Flight`, where "landed at" should equal "slot".
- [ ] While dragging, the whole screen (including around the bar's rounded corners) is dimmed except the selection.
- [ ] Clicking in the empty space just above the bar still reaches the app below.
- [ ] The bar grows **upward**: its bottom edge stays put, the text stays visible, and the caret stays in the text field.
- [ ] The app under the drag does **not** react (no text selected, no window moved).
- [ ] A second drag adds a second thumbnail, and **✕** removes one.
- [ ] Clicking a thumbnail shows that screenshot large above the bar. Clicking the preview, or pressing **Esc**, closes just the preview, and typing still goes to the bar meanwhile.
- [ ] Selecting text inside the composer with the mouse still works.

## 3. Keys

- [ ] **⌘↩** inserts a new line (the bar grows upward), and **Return** does not.
- [ ] **⌘T** turns the "Worktree" text orange, and again turns it grey. The label never changes.
- [ ] **⌘E** / **⌘⇧E** step through every folder in Claude Desktop's Folder menu, most recently used first, plus any from config.json.
- [ ] **⌘C** with nothing selected clears all text and screenshots (environment and Worktree stay). With text selected, ⌘C copies instead.
- [ ] **⌘V / ⌘A / ⌘Z** work in the text.

## 4. Draft

- [ ] Type something and add a screenshot, then press **Esc**. **⌘⇧Space** brings back the same text, thumbnails and toggles.
- [ ] Pressing **⌘⇧Space** while the composer is open closes it, and the draft is kept.

## 5. Sending

Have Claude Desktop running but work in another app (for example a browser).

- [ ] **Return** closes the composer after about a second. Claude Desktop does **not** come to the front and the app you were in keeps focus the whole time (menu bar name never changes, no flicker).
- [ ] In Claude Desktop's Code tab there is a new session in the environment's folder, with your prompt sent and the screenshot paths in it, and Claude has looked at the screenshots.
- [ ] **⌘T** on: the session runs in a new worktree. Off: it runs in the folder itself.
- [ ] **⌘E** to another folder: the session starts in that folder, including folders that are only in Claude Desktop's Folder menu (not the three on its new-session screen).
- [ ] After using a new folder in Claude Desktop, reopening the composer lists it.
- [ ] Every send adds a step-by-step entry to the send log (menu bar › Open Send Log).
- [ ] Sending while you are in the middle of a Claude Desktop conversation leaves that conversation untouched.
- [ ] With Claude Desktop quit, the bar says it isn't running and keeps the draft.
- [ ] With a config.json folder Claude Desktop can't find, the bar says so, Claude Desktop's Folder menu is closed again, and the draft is kept.
- [ ] An error can be selected with the mouse and copied with ⌘C, and the copy icon next to it copies the whole message.
- [ ] After a send, **⌘⇧Space** opens an empty composer.

## 6. Permissions and signing

- [ ] After `scripts/build-app.sh` and relaunching, ClaudeSnap does **not** ask for Screen Recording or Accessibility again.
- [ ] `codesign -d -r- build/ClaudeSnap.app` shows `certificate root = H"d79daf1b9d449e2460b5028245684509debcad8e"`.
