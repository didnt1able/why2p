# Torrents<no value>

The **Torrents** screen (under **Host & Share**) is a full-featured native I2P BitTorrent client powered by the Go backend's SAMv3 engine (`/api/torrents`). All peer traffic stays inside I2P.

![I2P Desktop Torrents screen](/images/screenshots/torrents.webp)

## Three Switchable Layouts (v0.2.3)

Switch layouts from the toolbar — your preference (`torrentsLayout`) is persisted in `~/.config/i2pd-desktop/app.json`:

| Layout | Style |
| --- | --- |
| **Classic** (`classic`) | Full sortable table on top with a resizable bottom detail inspector |
| **Side** (`side`) | Compact torrent list on the left paired with a side inspector |
| **Rail** (`rail`) | Compact rail layout optimized for narrower desktop windows |


## Adding, Copying & Exporting Torrents

- **Drag-and-drop onto the Torrents screen:** Drop `.torrent` files or magnet links directly onto the window to add them immediately.
- **qBittorrent-style Copy & Export menu:** Copy magnet URIs, info hashes, or torrent names, and export `.torrent` files cleanly.
- **Fixed-height piece-map bar (`v0.2.6`):** Displays piece completion in a sleek fixed-height bar inside the inspector without overflowing on huge torrents.
- **SAMv3 status badge:** Shows `SAM ready` when `127.0.0.1:7656` is reachable, or offers a one-click **Enable SAMv3** button if disabled.
- **Global speed limits, search & sorting:** Filter by status, search by name, sort by progress/speed/size, and set global download/upload limits.

## Drag-and-Drop Create & Seed (v0.2.7)

{{< callout context="tip" title="New in v0.2.7 (PR #26)" >}}
Click **Create** (or drag a file or folder directly onto the **Create** button / inside the **SharePathDialog**). I2P Desktop automatically detects whether you dropped a single file or a directory, builds the `.torrent` metainfo, and starts seeding it over SAMv3.
{{< /callout >}}
