# Following Ghostty

dense's changes sit on top of a Ghostty release tag. To move to a new one:

```sh
git fetch ghostty refs/tags/v1.5.0:refs/tags/ghostty-v1.5.0
git merge ghostty-v1.5.0
```

Use a merge commit, never a squash, or every later merge conflicts.
