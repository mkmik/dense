# dense

A native Mac terminal you can close without stopping your shells. They can run
on this Mac or on other machines.

![dense](images/screenshot.png)

- **Close it and come back.** Your shells run in the background, not inside the
  window. When you open dense again, you see the same screen and can scroll
  back.
- **Use other machines too.** A shell can run on another machine. dense connects
  to it over SSH and shows it in the same sidebar.
- **See what needs you.** You group tabs into Spaces, for example one per task.
  A dot next to each Space shows if a program in it is working, is done or needs
  you. The program has to report this. Claude Code does.

dense is a fork of [Ghostty](https://github.com/ghostty-org/ghostty), which
draws the terminal. The sidebar is in the spirit of
[Superlogical's Rex](https://www.superlogical.com/).

dense is only the window. It needs two small programs:
[den](https://github.com/mkmik/den) keeps a shell running, and
[dennet](https://github.com/mkmik/dennet) remembers your Spaces and tabs.
[How it fits together](docs/src/how-it-fits-together.md)
explains why they are separate.

On an Android phone, [denoise](https://github.com/mkmik/denoise) shows the same
Spaces: see which agents need you, and answer them, over SSH.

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
