# Build

Needs Zig 0.17 and Xcode 26.

```sh
zig build -Doptimize=ReleaseFast -Dxcframework-target=native
open zig-out/Dense.app
```

dense has its own bundle ID (`pub.mkm.dense`), so it can be installed and
run alongside Ghostty. It needs [dennet](https://github.com/mkmik/dennet)
running at `~/.local/state/dennet/dennet.sock`, or at the socket set with
`dennet-socket` in the [config](config.md).
