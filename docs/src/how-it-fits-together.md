# How it fits together

dense is one part of a terminal multiplexer. Like tmux, it keeps shells running
when you are not connected to them. Unlike tmux, it is not one program but
three, and each has one job:

| | job | how many |
|---|---|---|
| [**den**](https://github.com/mkmik/den) | Keeps one shell running, with its screen and scrollback. | one per shell |
| [**dennet**](https://github.com/mkmik/dennet) | Keeps the list of Spaces, tabs (its API calls them Surfaces) and dens, and starts the dens. | one per machine |
| **a front end** | Shows it all to you. [dense](introduction.md) is the one for the Mac. | as many as you like |

```text
 ┌──────────────────────────────┐
 │          front end           │
 └──────┬────────────────┬──────┘
        │ Spaces, tabs   │ keys, screen
 ┌──────▼──────┐  ┌──────▼──────┐
 │   dennet    ├──►     den     │  one per shell
 └─────────────┘  └─────────────┘
```

## Why three programs

In tmux, one server holds every shell, so updating it means stopping them all.
Here nothing holds every shell:

- **Update one part at a time.** You can restart dennet or the front end, and
  the shells keep running. A den can switch to a new version of itself without
  stopping its shell.
- **A crash stays small.** If a den crashes, you lose one shell.
- **Use only what you need.** den works without the other two. dennet speaks
  the Kubernetes API, so scripts and `kubectl` can read and change what a front
  end shows.

## Other machines

Each machine runs its own dennet and dens. Your dennet reaches the others over
SSH and copies nothing: a shell, and its entry in the list, stay on the machine
where the shell runs.
