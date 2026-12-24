# Overview<no value>

**I2P Desktop** ([didnt1able/why2p](https://github.com/didnt1able/why2p)) is a native Linux desktop control panel for the [i2pd](https://i2pd.website/) I2P router. It packages `i2pd`, a local Go management backend, and a Flutter Linux desktop UI into a single portable `x86_64` AppImage.

{{< callout context="note" title="Everything stays on loopback" >}}
The Go management API, HTTP proxy, SOCKS5 proxy, SAMv3 bridge, I2PControl RPC, and web console all bind strictly to `127.0.0.1`. The backend also enforces a per-launch random bearer token and automatically hardens local binds in `i2pd.conf` on startup.
{{< /callout >}}

## Architecture

I2P Desktop runs three tightly coordinated components inside one desktop session:

| Layer | Technology | Role |
| --- | --- | --- |
| **Router** | Bundled `i2pd` binary | Connects to the I2P network, builds tunnels, hosts eepsites, and serves local proxies |
| **Backend** | Go daemon (`i2pd-desktop-backend`) | Supervises `i2pd`, manages configs/keys/backups/updates, runs the SAMv3 torrent engine, and exposes the `127.0.0.1` REST API |
| **Frontend** | Flutter Linux desktop app | Renders the 13-screen desktop UI, live charts, world map, Site Studio, and system tray integration |

The AppImage mount itself is treated as read-only. All mutable configuration, keys, logs, addressbooks, eepsites, and torrent data live in standard XDG directories (`~/.config/i2pd-desktop/` and `~/.local/share/i2pd-desktop/`).

## Grouped Navigation in v0.2.8

The desktop sidebar organizes all 13 screens into four functional groups plus Settings:

- **Overview** — [Dashboard](/docs/screens/dashboard/), [Metrics](/docs/screens/metrics/), [Logs](/docs/screens/logs/)
- **Routing** — [Network](/docs/screens/network/), [Tunnels](/docs/screens/tunnels/), [Services](/docs/screens/services/), [Router](/docs/screens/router/)
- **Browse** — [Browser](/docs/screens/browser/), [Addressbook](/docs/screens/addressbook/), [Directory](/docs/screens/directory/)
- **Host & Share** — [Torrents](/docs/screens/torrents/), [Eepsites](/docs/screens/eepsites/)
- **System** — [Settings](/docs/screens/settings/) (Appearance, In-App AppImage Updater, Tray, Autostart, Encrypted Backups)

## Where to go next

{{< card-grid >}}
{{< link-card title="Install I2P Desktop" description="Download the v0.2.8 AppImage, make it executable, and enable in-app updates." href="/docs/getting-started/install/" >}}
{{< link-card title="First Start Guide" description="Understand bootstrap, NAT/firewall states, and launching your first I2P browser." href="/docs/getting-started/first-start/" >}}
{{< link-card title="What's New in v0.2.8" description="Review every major improvement from v0.2.0 through v0.2.8." href="/docs/getting-started/whats-new/" >}}
{{< link-card title="Ports & Backend API" description="Inspect every local port and loopback API endpoint." href="/docs/reference/ports-and-api/" >}}
{{< /card-grid >}}
