# Config

Same format as Ghostty, in `~/.config/dense/config.ghostty`. A Ghostty config
can be copied as is. Every Ghostty key works; dense adds these.

## `dennet-socket`

The Unix socket of the [dennet](https://github.com/mkmik/dennet) dense talks
to. Unset, it is `~/.local/state/dennet/dennet.sock`. Read once, when dense
starts. Given on the command line, it starts one instance on another dennet:

```sh
open -n Dense.app --args --dennet-socket=/path/to/dennet.sock
```

## `live-terminals`

How many tabs a window keeps a terminal for: the ones shown last. Default 10.
Each costs some 30 MB, mostly GPU memory. When there are more, the terminal of
the tab shown longest ago is freed. Its den keeps running, and the tab
attaches to it again when shown. Tabs on screen always keep theirs, so 0 frees
every tab as soon as it is hidden.

It also bounds how many Extension panels dense keeps up to date.

## `sidebar-box`

A box in the sidebar, under the Space tree, as `name:lines`: its name and its
height in lines of the terminal font. A box shows the selected Space's
Surfaces whose `spec.placement` is its name.

```ini
sidebar-box = details:8
sidebar-box = notes:6
```

Every name a Surface uses gets a box whether it is listed or not. Listed ones
come first, in the order written, then the others by name, 8 lines tall.
Lines can be left out (`sidebar-box = notes`), for 8. Dragging a box's top
edge overrides its height; double-clicking the edge goes back to the
configured one. An empty value clears the list.
