# I2P Desktop

Self-contained Linux x86_64 desktop application for the [i2pd](https://i2pd.website/) router. The AppImage bundles a real `i2pd` binary, a Go control backend, and a Flutter Material 3 frontend so the host does not need `i2pd` installed.

Target desktop: Bazzite / Fedora Atomic (x86_64, KDE Wayland with X11 fallback).

## Features

- Start, stop, restart, and graceful shutdown of the bundled router
- Live status, interactive bandwidth chart, tunnel activity gauges, peers, and logs
- Quit hides the window and tray immediately, then stops the backend and i2pd within a few seconds
- I2P-only torrents over SAMv3, plus qBittorrent and BiglyBT setup help
- Optional NAT-PMP auto-sync for VPN port forwarding, off unless you turn it on. It binds to the VPN address, derives a point-to-point gateway when the route has no via, and renews the UDP and TCP mapping
- System tray with minimize-to-tray, desktop notifications, and start-on-login
- Accent colors and Light/Dark/System themes
- Settings updater that checks GitHub Releases and can replace a writable AppImage in place
- Network interface picker, performance presets, VPN route diagnostics, and NAT reachability
- `i2pd.conf` and `tunnels.conf` editors, including raw advanced editing. Tunnel Apply enables or disables a tunnel, keeps a disabled tunnel out of the file i2pd loads, and reloads the router
- Address book, subscriptions, local `.i2p` hosts, confirmed delete, and a curated `.i2p` directory
- A new launch replaces an already running I2P Desktop: it stops the previous app, backend, and managed router, then starts this one
- Eepsite Studio with templates, multi-file editing, live preview, hit stats, and `.i2p` registration helper
- Reverse-proxy eepsites can rewrite Host/Origin/Referer so local apps accept I2P logins
- `.dat` destination key management
- HTTP / SOCKS5 / SAM / I2CP / BOB / I2PControl / web console toggles
- Isolated I2P browser launch for native, Flatpak, discovered, and custom browsers, including ephemeral sessions that wipe the temporary profile
- Encrypted backup and restore of keys, configs, addressbook files, and eepsites
- Local PAC file and proxy health check
- Runtime state in XDG directories (`~/.config/i2pd-desktop/`, `~/.local/share/i2pd-desktop/`)

## Build

Requirements: Go 1.27.5+, Flutter Linux desktop SDK, CMake, a C++20 compiler, Boost, OpenSSL, zlib, and AppImage tools (`linuxdeploy`, `appimagetool`).

```bash
./scripts/build_appimage.sh
```

The script writes `dist/I2PD-Desktop-x86_64.AppImage`.

## GitHub Actions

Pushes to `main`, pull requests, and manual runs build the Linux x86_64 AppImage with `scripts/build_appimage.sh` and upload `I2PD-Desktop-x86_64.AppImage` as a workflow artifact. Download it from the GitHub Actions run.

Version tags named `v*` also attach that AppImage to the GitHub Release for the tag.

Pinned builder versions live in `packaging/versions.env` (`i2pd`, Go, Flutter, GeoIP month). A weekly scheduled workflow checks upstream releases and, when a major update lands, records the new pins, runs `go test -race ./...`, `flutter analyze`, and `flutter test`, rebuilds the AppImage, and opens or updates the `chore/scheduled-package-updates` pull request. Trigger the same check manually with **Scheduled package update** and optional `force_rebuild`.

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
