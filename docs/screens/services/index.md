# Services & Bridges<no value>

The **Services** screen lets you enable, disable, and inspect every local proxy and protocol bridge exposed by your bundled `i2pd` router.

![I2P Desktop Services screen](/images/screenshots/services.webp)

## Managed Local Services

All services are hardened onto `127.0.0.1` by the backend on every launch:

| Service | Default State | Default Port | Purpose |
| --- | --- | --- | --- |
| **HTTP Proxy** | Enabled | `127.0.0.1:4444` | Browse `.i2p` and `.b32.i2p` sites with address helper enabled |
| **SOCKS5 Proxy** | Enabled | `127.0.0.1:4447` | SOCKS5 tunneling for apps (optional outproxy disabled by default) |
| **SAMv3 Bridge** | Enabled | `127.0.0.1:7656` (TCP) / `7655` (UDP) | Required by the built-in I2P Torrents client and SAM apps |
| **I2PControl RPC** | Enabled | `127.0.0.1:7650` | Local telemetry and control channel with random generated password |
| **i2pd Web Console** | Enabled | `http://127.0.0.1:7070/` | Upstream `i2pd` diagnostic web UI with strict headers |
| **I2CP** | Disabled | `127.0.0.1:7654` | Native I2P client protocol for compatible apps |
| **BOB** | Disabled | `127.0.0.1:2827` | Legacy Basic Open Bridge |

See [Ports & Backend API](/docs/reference/ports-and-api/) for full endpoint details.
