# ClaudeSnap

## Manual testing

After a change, always install it to ~/Applications and restart it so it can be tested by hand. This quits any running ClaudeSnap, wherever it was launched from:

```bash
scripts/build-app.sh --install && pkill -x ClaudeSnap; open ~/Applications/ClaudeSnap.app
```

In a worktree, `.signing/` only exists in the main checkout: symlink it in for the build, then remove the link (it is not git-ignored as a link). See MANUAL_TESTS.md for what to check.
