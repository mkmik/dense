# How it fits together

Your shells keep running when no window shows them, as in tmux. Three programs
work together to do this:

| | what it does | how many |
|---|---|---|
| [**den**](https://github.com/mkmik/den) | Keeps one shell running and remembers what is on its screen. | one per shell |
| [**dennet**](https://github.com/mkmik/dennet) | Remembers your Spaces and tabs, and starts the dens. | one per machine |
| **an app** | Shows you the shells and sends them what you type. [dense](introduction.md) is the app for the Mac. [denoise](https://github.com/mkmik/denoise) is the app for Android. | any number |

```text
 ┌──────────────────────────────┐
 │      an app, like dense      │
 └──────┬────────────────┬──────┘
        │ Spaces, tabs   │ keys, screen
 ┌──────▼──────┐  ┌──────▼──────┐
 │   dennet    ├──►     den     │  one per shell
 └─────────────┘  └─────────────┘
```

dennet calls a tab a Surface. You will see that name in its API and in dense's
[config](config.md).

## Why they are separate

tmux uses one program for all your shells. To update it, you have to stop them
all. Here each shell has its own den:

- **You can update one part at a time.** Your shells keep running while dense or
  dennet restarts. You can also update a den without stopping its shell.
- **A crash stays small.** If a den crashes, you lose only its shell.
- **You can use the parts alone.** den works without dennet and dense. Scripts
  can read and change your Spaces and tabs through dennet. It speaks the
  Kubernetes API, so `kubectl` works too.

## Other machines

Each machine has its own dennet and its own dens. Your Mac connects to them over
SSH. Nothing is copied to your Mac: the shell runs on the other machine, and its
tab is remembered there. So it keeps running when your Mac is off.

[dennet's README](https://github.com/mkmik/dennet#remote-hosts) shows how to add
a machine.
