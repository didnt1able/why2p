# Router & NetDB<no value>

The **Router** screen exposes low-level `i2pd` router controls, NetDB reseed operations, destination key management, and raw `i2pd.conf` access.

![I2P Desktop Router screen](/images/screenshots/router.webp)

## Router & NetDB Controls

- **Reseed now (`/v1/router/reseed`):** Trigger an immediate HTTPS reseed if your NetDB peer count is low. Reseed certificate verification (`reseed.verify = true`, threshold `25`) is enabled by default.
- **Floodfill & Transit roles:** Configure whether your router participates as a floodfill node (disabled by default) and tune performance presets (`/v1/presets/performance`).
- **Destination keys (`.dat`):** List, import, export, back up, and download destination keys stored in your router data directory via `/v1/keys*`.
- **Raw `i2pd.conf`:** Inspect or edit `~/.config/i2pd-desktop/i2pd.conf` directly via `/v1/config/raw` while the backend keeps loopback safety locks intact.
