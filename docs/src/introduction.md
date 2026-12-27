# dense

A native Mac terminal you can close without stopping your shells. They can run
on this Mac or on other machines.

![dense](screenshot.png)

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
[How it fits together](how-it-fits-together.md)
explains why they are separate.

On an Android phone, [denoise](https://github.com/mkmik/denoise) shows the same
Spaces: see which agents need you, and answer them, over SSH.
