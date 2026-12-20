# I2P Desktop

Self-contained Linux x86_64 desktop application for the [i2pd](https://i2pd.website/) router. The AppImage bundles a real `i2pd` binary, a Go control backend, and a Flutter Material 3 frontend so the host does not need `i2pd` installed.

Target desktop: Bazzite / Fedora Atomic (x86_64, KDE Wayland with X11 fallback).

## Features

- Start, stop, restart, and graceful shutdown of the bundled router
- Live status, bandwidth graph, tunnels, peers, and logs
- Network interface picker (`ifname`, `ifname4`, `ifname6`, `address4`, `address6`)
- `i2pd.conf` and `tunnels.conf` editors, including raw advanced editing
- Address book, subscriptions, local `.i2p` hosts, and confirmed delete of any entry
- Built-in eepsite hosting, static/proxy local servers, and `.dat` destination key management
- HTTP / SOCKS5 / SAM / I2CP / BOB / I2PControl / web console toggles
- Isolated I2P browser launch with proxy leak protection
- Local PAC file and proxy health check
- Runtime state in XDG directories (`~/.config/i2pd-desktop/`, `~/.local/share/i2pd-desktop/`)

## Build

Requirements: Go 1.22+, Flutter Linux desktop SDK, CMake, a C++20 compiler, Boost, OpenSSL, zlib, and AppImage tools (`linuxdeploy`, `appimagetool`).

```bash
./scripts/build_appimage.sh
```

The script writes `dist/I2PD-Desktop-x86_64.AppImage`.

## Test

```bash
(cd backend && go test ./...)
(cd frontend && flutter analyze && flutter test)
```

## Runtime layout

| Path | Purpose |
| --- | --- |
| `~/.config/i2pd-desktop/` | `i2pd.conf`, `tunnels.conf`, app settings |
| `~/.local/share/i2pd-desktop/` | router data, logs, address book, browser profile |

The AppImage mount is treated as read-only. The Go API binds only to `127.0.0.1` and requires a per-launch bearer token.
