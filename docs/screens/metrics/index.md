# Metrics & Peer Quality<no value>

The **Metrics** screen provides deep visibility into your router's network footprint, peer geography, bandwidth history, and peer profile quality — heavily expanded across `v0.2.0` through `v0.2.3`.

![I2P Desktop Metrics screen](/images/screenshots/metrics.webp)

## Interactive World Map & Country Flags

- **Live & Lifetime toggle:** Switch between currently connected peers and lifetime observed router addresses.
- **Scrollable country breakdown:** Displays local country flags, peer counts, and percentage share next to the world map. Hovering or clicking a country highlights it on the map.
- **Responsive KPI row:** Automatically scales across narrow and wide desktop windows without clipping (`v0.2.3`).

## Local Bandwidth History & Peer Mix

- **24h and 7d charts:** Plots raw local bandwidth samples collected by the Go backend so early charts remain accurate without artificial smoothing.
- **Tunnel health & transport mix:** Summarizes NTCP2/SSU2 transport sessions and tunnel build health.

## Peer Quality & Profiled Peers Table

Added in `v0.2.1` and paginated in `v0.2.3`, **Peer Quality** reads `i2pd`'s local peer profiles and merges them with active transport sessions via `/v1/metrics/peers`:

| Feature | Details |
| --- | --- |
| **Pool Score & Rating** | Overall health score across profiled peers plus tunnel acceptance rate (`agreed`, `declined`, `nonReplied`) |
| **Tier Breakdown** | Percentage and counts of **Good**, **Fair**, **Poor**, and **Unreachable** peers |
| **Paginated Peers Table** | 10 peers per page with live search, tier filter, transport filter, and sorting by score, country, tunnel acceptance, usage, traffic, or last unreachable |
| **Clear Stale Profiles** | One-click cleanup (`POST /v1/metrics/peers/clear-stale`) to prune stale peer profile files |
