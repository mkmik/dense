# dense

A native Mac terminal whose shells keep running when you close it, on this Mac
or on other machines.

![dense](images/screenshot.png)

- **Close it and come back.** Shells run in the background. When you connect
  again, the screen and scrollback are still there.
- **Other machines, same sidebar.** dense reaches them over SSH and shows their
  shells next to the ones on your Mac.
- **See what needs you.** Tabs are grouped into Spaces. A dot on each Space
  shows if a program in it is working, done or waiting for you. Coding agents
  such as Claude Code report this.

dense is a fork of [Ghostty](https://github.com/ghostty-org/ghostty), which
draws the terminal. The sidebar is in the spirit of
[Superlogical's Rex](https://www.superlogical.com/).

dense is only the window. Two other programs keep the shells running and
remember your Spaces: [den](https://github.com/mkmik/den) and
[dennet](https://github.com/mkmik/dennet).
[How it fits together](docs/src/how-it-fits-together.md)
explains the split.

## Extensions

Other programs can add their own UI to dense: boxes in the sidebar and
whole tabs. They describe it with [A2UI](https://a2ui.org) and dense draws
it with native widgets. [dowt](https://github.com/mkmik/dowt) is one such
Extension.

## Build

Needs Zig 0.17 and Xcode 26.

    zig build -Doptimize=ReleaseFast -Dxcframework-target=native
    open zig-out/Dense.app

dense has its own bundle ID (`pub.mkm.dense`), so it can be installed and
run alongside Ghostty. It needs dennet running at
`~/.local/state/dennet/dennet.sock`, or at the socket set with
`dennet-socket` in the config.

## Config

Same format as Ghostty, in `~/.config/dense/config.ghostty`. A Ghostty config
can be copied as is.

## Following Ghostty

dense's changes sit on top of a Ghostty release tag. To move to a new one:

    git fetch ghostty refs/tags/v1.5.0:refs/tags/ghostty-v1.5.0
    git merge ghostty-v1.5.0

Use a merge commit, never a squash, or every later merge conflicts.

## License

MIT, like Ghostty. See [LICENSE](LICENSE).
