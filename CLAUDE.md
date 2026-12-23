# ClaudeSnap

## Manual testing

After a change, always install it to ~/Applications and restart it so it can be tested by hand. This quits any running ClaudeSnap, wherever it was launched from:

```bash
scripts/build-app.sh --install && pkill -x ClaudeSnap; open ~/Applications/ClaudeSnap.app
```

In a worktree, `.signing/` only exists in the main checkout: symlink it in for the build, then remove the link (it is not git-ignored as a link). See MANUAL_TESTS.md for what to check.

## When Claude Desktop changes its UI

Sends log each step to `~/Library/Logs/ClaudeSnap/send.log`, and a failure saves Claude's accessibility tree to `claude-ax-failure.txt` there. `open "claudesnap://probe"` opens a new session and saves each new-session menu (`probe-*.txt`); `open "claudesnap://probe?env=<name>&worktree=0|1"` or `?folder=<path>&worktree=0|1` runs the choose and Worktree steps without sending. Probes only run after `defaults write io.github.willemahmille.claudesnap CaptureSelfTest -bool true`; delete that key when done, since any web page can open these links. The shell itself has no Accessibility access, so drive Claude through these hooks.
