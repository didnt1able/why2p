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
- Settings updater that checks GitHub Releases, can replace a writable AppImage in place, and in the container WebUI reports when a newer image is available
- Network interface picker, performance presets, VPN route diagnostics, and NAT reachability
- `i2pd.conf` and `tunnels.conf` editors, including raw advanced editing. Tunnel Apply enables or disables a tunnel, keeps a disabled tunnel out of the file i2pd loads, and reloads the router
- Address book, subscriptions, local `.i2p` hosts, confirmed delete, and a curated `.i2p` directory
- A new launch replaces an already running I2P Desktop: it stops the previous app, backend, and managed router, then starts this one
- Eepsite Studio with starter templates, hit stats, and `.i2p` registration helper
- Reverse-proxy eepsites can rewrite Host/Origin/Referer so local apps accept I2P logins
- `.dat` destination key management
- HTTP / SOCKS5 / SAM / I2CP / BOB / I2PControl / web console toggles
- Isolated I2P browser launch for native, Flatpak, discovered, and custom browsers, including ephemeral sessions that wipe the temporary profile
- Encrypted backup and restore of keys, configs, addressbook files, and eepsites
- Local PAC file and proxy health check
- Runtime state in XDG directories (`~/.config/i2pd-desktop/`, `~/.local/share/i2pd-desktop/`)

## Build

Requirements: Go 1.27.5+, Flutter Linux desktop SDK, CMake, a C++20 compiler, Boost, OpenSSL, zlib, AppImage tools (`linuxdeploy`, `appimagetool`), `zsyncmake`, and `readelf`.

```bash
./scripts/build_appimage.sh
```

The script writes `dist/I2PD-Desktop-x86_64.AppImage` and `dist/I2PD-Desktop-x86_64.AppImage.zsync`. The AppImage embeds GitHub update information so Gear Lever, AppImageUpdate, and `appimageupdatetool` can find later releases:

```
gh-releases-zsync|didnt1able|why2p|latest|I2PD-Desktop-x86_64.AppImage.zsync
```

Keep the AppImage file name `I2PD-Desktop-x86_64.AppImage`. The update string looks up that stable name on the latest GitHub Release.

## Updates with Gear Lever or AppImageUpdate

Install a release AppImage that already contains the embedded update information, then let Gear Lever manage it. Gear Lever reads `.upd_info` with `readelf` and, for `gh-releases-zsync`, queries `didnt1able/why2p` latest release for `I2PD-Desktop-x86_64.AppImage.zsync`. No extra repository URL is required when that section is present.

If an older copy has no update information, set Gear Lever's update source to GitHub, repository `didnt1able/why2p`, and release file name `I2PD-Desktop-x86_64.AppImage` or `I2PD-Desktop-x86_64.AppImage.zsync`.

AppImageUpdate and `appimageupdatetool` use the `.zsync` file for a delta download. Gear Lever uses the `.zsync` SHA-1 to detect a newer file, then downloads the AppImage from the same release.

Delta updates start with the first GitHub Release that ships both the AppImage with embedded update information and `I2PD-Desktop-x86_64.AppImage.zsync`. Copies from earlier releases need one full download of that first update-enabled AppImage before later zsync updates can apply. Settings → Updates still downloads the full AppImage and checks the GitHub SHA-256 digest.

## GitHub Actions

Pushes to `main`, pull requests, and manual runs build the Linux x86_64 AppImage with `scripts/build_appimage.sh` and upload `I2PD-Desktop-x86_64.AppImage` as a workflow artifact. Download it from the GitHub Actions run.

Version tags named `v*` also attach that AppImage, its `.sha256`, and `I2PD-Desktop-x86_64.AppImage.zsync` to the GitHub Release for the tag.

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

## Container / VPS WebUI

The same backend can serve the Flutter UI in a browser. Desktop AppImage behaviour is unchanged: the Linux app still uses a local token, tray, `xdg-open`, and the AppImage updater. The WebUI Settings → Updates card checks GitHub Releases and shows the current and latest versions. Containers cannot replace themselves in place; pull a new image and restart.

Build and run with Podman or Docker:

```bash
cp .env.example .env
podman compose up -d --build
# or: docker compose up -d --build
```

On first launch, open the WebUI and set a password on the welcome screen. The server stores only a salted hash in `/data`. Later restarts reuse that hash and show the normal sign-in screen. Complete that first-launch setup before exposing the WebUI beyond localhost. If `/data/web-password.hash` exists but is empty or invalid, startup stops and reports the file path; delete or restore that file before starting again.

The default publish binds are localhost-only:

- WebUI: `http://127.0.0.1:8080`
- HTTP proxy: `127.0.0.1:4444`
- SOCKS5: `127.0.0.1:4447`
- SAM: `127.0.0.1:7656`

Open the I2P router port `45678` TCP+UDP on the VPS firewall. HTTP, SOCKS5, and SAM stay on loopback inside the container unless you set `WHY2P_EXPOSE_PROXIES=true`. Docker and Podman port maps reach the container interface, so enable that opt-in before using the published proxy ports. Keep the host publishes on `127.0.0.1`. From a laptop:

```bash
ssh -N -L 8080:127.0.0.1:8080 -L 4444:127.0.0.1:4444 -L 4447:127.0.0.1:4447 user@YOUR.VPS.HOST
```

Then open `http://127.0.0.1:8080` and point a browser at the forwarded HTTP proxy `127.0.0.1:4444` to visit `.i2p` sites.

For a public WebUI, put Caddy, Nginx, or Tailscale in front and terminate HTTPS. The session cookie is marked `Secure` when the request is TLS or `X-Forwarded-Proto: https`. Cookie-authenticated writes and first-launch setup also require a matching `Origin` or `Sec-Fetch-Site: same-origin`. Forward the public `Host` header through the reverse proxy so that check sees the same host the browser used. If you terminate TLS on a reverse proxy, set `WHY2P_TRUSTED_PROXIES` to that proxy's address so login rate limiting can use the real client IP.

`WHY2P_WEB_PASSWORD` is optional. When it is set and non-empty, first-launch setup is skipped and the WebUI authenticates against that value. Use it for automated or headless deployments, or to reset access without deleting `/data`. When it is unset, the container waits for the first-launch password instead of generating one in the logs.

Persistent state lives in `/data` (i2pd, keys, eepsites, settings) and `/downloads` (torrents). On SELinux hosts such as Fedora or Bazzite, bind-mount those paths with `:Z`.

Published images: `ghcr.io/didnt1able/why2p:latest` and version tags. Tagged image builds inject that semver so the WebUI update check can compare against GitHub Releases.

The image is labeled `io.containers.autoupdate=registry`, so Podman can refresh it from the registry. With a Quadlet unit:

```ini
[Container]
Image=ghcr.io/didnt1able/why2p:latest
AutoUpdate=registry
```

Then enable the timer and, if you want an immediate refresh:

```bash
systemctl --user enable --now podman-auto-update.timer
podman auto-update
```

Manual update:

```bash
podman pull ghcr.io/didnt1able/why2p:latest
systemctl --user restart why2p
# or, from a compose checkout:
podman compose pull && podman compose up -d
docker compose pull && docker compose up -d
```
