# dense

A native Mac terminal whose shells keep running when you close it, on this Mac
or on other machines.

![dense](screenshot.png)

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
[How it fits together](how-it-fits-together.md)
explains the split.
