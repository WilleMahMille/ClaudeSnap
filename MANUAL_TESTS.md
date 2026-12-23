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

- [ ] **⌘⇧Space** shows a thin, single-row glass bar at the bottom center of the screen **instantly**, with a very quick (0.1 s) fade-and-rise and no jump. With Settings › Animate opening off, it just appears.
- [ ] Opening feels instant even right after launch. Timings: `/usr/bin/log show --last 2m --info --predicate 'subsystem == "io.github.willemahmille.claudesnap" AND category == "timing"'` ("shown" should be well under 50 ms).
- [ ] There is no dark square outline around the rounded bar. The glass shows the live screen behind it: scrolling the app underneath moves what shows through, nothing stays frozen. During a drag the dim leaves the bar itself clear, so the bar does not darken.
- [ ] The glass is a light-to-mid grey (not near-black), with comfortable room between its edge and the text and controls. With a screenshot attached, the gap above the thumbnails matches the sides.
- [ ] Text in the bar keeps the same colour whatever is behind it (try over a white page and a dark one).
- [ ] The text field spans the full width with the controls on a line below it. On the left: the folder name in light grey with a small up/down chevron (no background), then two chips, "Worktree ⌘T" and "Create PR ⌘P". On the right: a "Send ↩" capsule, soft orange glass that brightens under the mouse when there is text or a screenshot, and a quiet grey (no hover) when there is nothing to send. Send is always enabled; with nothing to send it beeps.
- [ ] Hovering an off chip lightens its fill a little; hovering **Clear** brightens its text. With both chips on, they merge into one capsule with a faint light seam between them.
- [ ] Hovering the folder name only brightens its text a little (no background, nothing moves).
- [ ] Clicking the folder name opens a lighter Liquid Glass drop-down that grows upward out of it: the current folder is the bottom row, exactly where the name was (nothing shifts), and the other folders are stacked above it, the next one first. The rows rise in one after another as it opens. Hovering or ↑/↓ moves a single rounded highlight pill, which glides to the new row on a small spring, and that row's text brightens; clicking one switches to it (the name rolls) without closing the composer. Switching between folders with names of different lengths, the Worktree and Create PR chips glide with the name's width; they never jump.
- [ ] With the drop-down open, **↑** / **↓** move the highlight, **Return** picks, **Esc** closes it (not the composer), and typing closes it and types. A click anywhere else closes only the drop-down, and the app under the click does not react.
- [ ] **Clear ⌘C** appears (scaling in) to the left of Send only when there is text or a screenshot, and clicking it clears both.
- [ ] The caret is already in the text field.
- [ ] The screen is **not** dimmed.
- [ ] The menu bar still shows the other app's name.
- [ ] Typing goes straight into the composer.

## 2. Mouse

- [ ] A plain **click** outside the bar closes it (the draft is kept), and the click still works in the app you clicked (a button presses, a link opens). Nothing dims.
- [ ] **Click and drag** dims the screen with an orange outline and a size label. The outline is under the mouse from the very first frames of the drag, with no lag at the start, including the first drag after opening the composer. The grey over the screen fades in quickly (about a tenth of a second) instead of snapping on; the outline itself is there at once. A press counts as a drag once the mouse moves 2 points. When you let go, the selected region lifts off **immediately** (no pause), shrinks and flies into its thumbnail slot while the bar smoothly grows upward to make room. The outline stays until the lifted image covers it: no frame shows neither. Add more than a row's worth (about 6): thumbnails wrap onto a second row and the bar grows; past two rows the strip scrolls, and each new screenshot lands in view.
- [ ] The thumbnail lands exactly in its slot. To check numerically: `/usr/bin/log show --last 2m --predicate 'subsystem == "io.github.willemahmille.claudesnap"' --info | grep Flight`, where "landed at" should equal "slot".
- [ ] While dragging, the whole screen (right up to the bar's rounded corners) is dimmed except the selection and the bar.
- [ ] Clicking in the empty space just above the bar still reaches the app below.
- [ ] The bar grows **upward**: its bottom edge stays put, the text stays visible, and the caret stays in the text field.
- [ ] The app under the drag does **not** react (no text selected, no window moved).
- [ ] A second drag adds a second thumbnail, and the small dark round **✕** on its top-right corner removes one.
- [ ] With three or more thumbnails, click **✕** rapidly on one after another, and several times on the same spot: every click removes exactly one screenshot, and the ✕ never stops responding.
- [ ] Clicking a thumbnail shows that screenshot large above the bar, with an orange outline on its thumbnail. Clicking the same thumbnail again closes it; clicking another switches to it.
- [ ] The preview zooms out of its thumbnail when it opens and shrinks back into it when it closes.
- [ ] With the caret on the text's first line, **↑** selects a thumbnail (an orange ring just outside it, with a thin dark gap; the tile itself does not move). **←** / **→** move between thumbnails (wrapping around), **Space** opens the preview and **Space** again closes it, **Backspace** removes the selected screenshot and selects its neighbour, **↓** or **Esc** go back to the text. Typing a letter also goes back to the text and types it.
- [ ] With a preview open, **←** / **→** switch the preview along with the selection, and clicking the preview closes it.
- [ ] Below the first line, **↑** just moves the caret up, and Space/Backspace/arrows type and edit as usual.
- [ ] With a preview open, a click anywhere outside the preview and the bar closes only the preview: the composer stays, and the app under the click does **not** react.
- [ ] Removing the screenshot that is being previewed closes the preview.
- [ ] Selecting text inside the composer with the mouse still works.

## 2b. Settings

- [ ] Menu bar icon › **Settings…** (or ⌘, while ClaudeSnap is in front) opens a standard Settings window, and ClaudeSnap's own menu appears at the top left with Settings… ⌘, and Quit. Closing the window removes the Dock icon again.
- [ ] Each environment has an on/off switch. Turned-off ones are skipped by **⌘E** and missing from the folder menu on the next open. The last one that is on can't be turned off.
- [ ] **Animate opening** turns the opening animation on and off.

## 2c. Focus

- [ ] **⌘Tab** to another app closes the composer (the draft is kept).
- [ ] Opening Spotlight (or Raycast) while the composer is open closes it.
- [ ] Opening the environment menu (click the folder name) does **not** close it.

## 3. Keys

- [ ] **⌘↩** inserts a new line (the bar grows upward), and **Return** does not.
- [ ] **⌘T** lights the Worktree chip orange, its label rolling in from the top; again turns it off, the label rolling out the top. **⌘P** does the same for Create PR, independently of Worktree. With both on, the two chips slide together into one capsule, and apart again when one turns off. Nothing jumps. Turn Create PR on and click Worktree rapidly many times, then the other way round: each chip's text stays inside its capsule and both glide; nothing snaps.
- [ ] **⌘E** / **⌘⇧E** step through every folder in Claude Desktop's Folder menu, most recently used first, plus any from config.json. The name rolls (up for ⌘E, down for ⌘⇧E, one step the other way when wrapping around) and the width eases to the new name.
- [ ] **⌘C** with nothing selected clears all text and screenshots (environment and Worktree stay). With text selected, ⌘C copies instead.
- [ ] **⌘V / ⌘A / ⌘Z** work in the text.

## 4. Draft

- [ ] Type something and add a screenshot, then press **Esc**. **⌘⇧Space** brings back the same text, thumbnails and toggles.
- [ ] Pressing **⌘⇧Space** while the composer is open closes it, and the draft is kept.
- [ ] Type text that runs over several lines, both by wrapping and with **⌘↩**, then close and reopen a few times. The field opens showing every line (up to its maximum height) from the first frame, with no scrolling or hovering needed and no one-line flash.

## 5. Sending

Have Claude Desktop running but work in another app (for example a browser).

- [ ] **Return** closes the composer **immediately**; the send then finishes in the background. Claude Desktop does **not** come to the front and the app you were in keeps focus the whole time (menu bar name never changes, no flicker).
- [ ] In Claude Desktop's Code tab there is a new session in the environment's folder, with your prompt sent and the screenshot paths in it, and Claude has looked at the screenshots.
- [ ] **⌘T** on: the session runs in a new worktree. Off: it runs in the folder itself.
- [ ] For an SSH environment, the send follows **⌘T** both ways. When the Worktree choice in its Claude Desktop settings differs, ClaudeSnap changes and saves it first, and nothing else in the settings changes.
- [ ] **⌘P** on: the prompt ends with the instruction to commit on a new branch, push and open a pull request (check `prompt.txt` in a dry run). Off: no such line. The choice is remembered for the next snap.
- [ ] **⌘E** to another folder: the session starts in that folder, including folders that are only in Claude Desktop's Folder menu (not the three on its new-session screen).
- [ ] After using a new folder in Claude Desktop, reopening the composer lists it.
- [ ] Every send adds a step-by-step entry to the send log (menu bar › Open Send Log).
- [ ] Sending while you are in the middle of a Claude Desktop conversation leaves that conversation untouched.
- [ ] With Claude Desktop quit, the composer closes on Return, then opens again by itself with the draft and a red "Couldn't send: …" line saying Claude Desktop isn't running. It does not close again on its own.
- [ ] With a config.json folder Claude Desktop can't find, the composer reopens the same way with that error, Claude Desktop's Folder menu is closed again, and the draft is kept.
- [ ] An error can be selected with the mouse and copied with ⌘C, and the copy icon next to it copies the whole message.
- [ ] After a send, **⌘⇧Space** opens an empty composer.

## 6. Permissions and signing

- [ ] After `scripts/build-app.sh` and relaunching, ClaudeSnap does **not** ask for Screen Recording or Accessibility again.
- [ ] `codesign -d -r- build/ClaudeSnap.app` shows `certificate root = H"d79daf1b9d449e2460b5028245684509debcad8e"`.
