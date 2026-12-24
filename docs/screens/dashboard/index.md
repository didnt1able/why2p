# Dashboard<no value>

The **Dashboard** is your home screen in the **Overview** group. It combines real-time router telemetry from I2PControl (`127.0.0.1:7650`) with one-click lifecycle and browser actions.

![I2P Desktop Dashboard](/images/screenshots/dashboard.webp)

## Router Status & Quick Controls

At the top of the Dashboard you can inspect and control the bundled `i2pd` daemon:

- **Lifecycle controls:** Start, Stop, Restart, or trigger a **Graceful Shutdown** (lets participating transit tunnels finish cleanly before exiting).
- **Reachability & status pills:** Live state (`Ready`, `Starting`, `Stopped`), NAT/firewall reachability (`OK`, `Firewalled`, `Testing`), active peers, and uptime.
- **Quick I2P Browser launch:** Launches an isolated I2P browser using the browser you selected on the [Browser](/docs/screens/browser/) screen — persisted across restarts since `v0.2.8`.

## Live Bandwidth & Tunnel Activity

Below the summary KPIs, the Dashboard plots live inbound and outbound throughput alongside tunnel build activity:


- **Tunnel success rate:** Tracks how reliably your router builds exploratory, client, and transit tunnels.
- **Proxy endpoints at a glance:** Quick visibility into HTTP (`127.0.0.1:4444`), SOCKS5 (`127.0.0.1:4447`), and SAMv3 (`127.0.0.1:7656`) status.
- **Dark-mode contrast:** Updated in `v0.2.1` for crisp status dots and legible secondary metrics on dark surfaces.
