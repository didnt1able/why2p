# Ports & Backend API<no value>

All local listeners bind strictly to `127.0.0.1`. Values below are verified from `backend/internal/config/defaults.go`, `backend/internal/api/server.go`, and `backend/internal/api/hub.go`.

## Default Local Proxy & Router Ports

| Service | Address & Port | Enabled by Default |
| --- | --- | --- |
| **HTTP Proxy** | `127.0.0.1:4444` | Yes (`addresshelper = true`) |
| **SOCKS5 Proxy** | `127.0.0.1:4447` | Yes (`outproxy.enabled = false`) |
| **i2pd Web Console** | `http://127.0.0.1:7070/` | Yes (`strictheaders = true`) |
| **I2PControl RPC** | `127.0.0.1:7650` | Yes (random generated password) |
| **SAMv3 TCP / UDP** | `127.0.0.1:7656` / `7655` | Yes |
| **I2CP** | `127.0.0.1:7654` | No |
| **BOB** | `127.0.0.1:2827` | No |

## Local Go Backend API

The Go backend binds on loopback (`127.0.0.1`) and requires `Authorization: Bearer <token>` (or `?token=...` for SSE streams) on all `/v1/*` and `/api/*` routes. Only `/health` and `/proxy.pac` are unauthenticated.

| Area | Endpoints |
| --- | --- |
| **Health & PAC** | `GET /health`, `GET /proxy.pac` |
| **Status & Metrics** | `GET /v1/status`, `GET /v1/metrics`, `GET /v1/metrics/peers`, `POST /v1/metrics/peers/clear-stale` |
| **Router Lifecycle** | `/v1/router/start`, `/v1/router/stop`, `/v1/router/restart`, `/v1/router/shutdown-graceful`, `/v1/router/reseed` |
| **Config & Network** | `/v1/config`, `/v1/config/raw`, `/v1/config/interface`, `/v1/interfaces`, `/v1/network/diagnostics`, `/v1/network/natpmp` |
| **Tunnels & Presets** | `/v1/tunnels`, `/v1/tunnels/live`, `/v1/tunnels/raw`, `/v1/presets/tunnels`, `/v1/presets/performance` |
| **Browser & Proxy** | `/v1/browsers`, `/v1/browsers/custom`, `/v1/browser/launch`, `/v1/proxy/health` |
| **Desktop Settings** | `GET/POST /v1/desktop/settings` (persists `browserId`, `themeMode`, `torrentsLayout`, etc.), `/v1/desktop/events`, `/v1/desktop/tray` |
| **Addressbook & Directory** | `/v1/addressbook`, `/v1/addressbook/subscriptions`, `/v1/directory`, `/v1/domain-helper` |
| **Torrents** | `/api/torrents`, `/api/torrents/*` |
| **Eepsites Studio** | `/v1/eepsites`, `/v1/eepsites/studio`, `/start`, `/stop`, `/files`, `/open`, `/live`, `/health`, `/rebuild`, `/deploy`, `/vanity`, `/logs/clear` |
| **Keys & Backups** | `/v1/keys`, `/import`, `/export`, `/backup`, `/download`, `/v1/backup/export`, `/v1/backup/restore` |
| **Logs** | `/v1/logs`, `/v1/logs/stream`, `/v1/logs/clear`, `/v1/logs/export` |
| **AppImage Updater** | `/v1/update/check`, `/v1/update/status`, `/v1/update/install`, `/v1/update/restart` |
