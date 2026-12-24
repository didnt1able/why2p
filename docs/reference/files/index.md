# Files & Directories<no value>

I2P Desktop treats its mounted AppImage as read-only and stores all runtime state in standard XDG base directories (`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME`), verified directly from `backend/internal/xdg/xdg.go`.

## Configuration (`~/.config/i2pd-desktop/`)

| Path | Purpose |
| --- | --- |
| `i2pd.conf` | Primary `i2pd` router configuration (loopback binds hardened automatically on startup) |
| `tunnels.conf` | Client and server tunnel definitions managed by the Tunnels screen |
| `tunnels.d/` | Modular drop-in tunnel configuration files |
| `app.json` | Desktop settings: `minimizeToTray`, `notifications`, `startOnLogin`, `accent`, `themeMode`, `natpmp`, `natpmpGateway`, `torrentsLayout`, and `browserId` (`v0.2.8`) |
| `browsers.json` | User-added custom browser definitions |
| `eepsites.json` | Site Studio metadata and configuration for hosted eepsites |

## Runtime Data & Logs (`~/.local/share/i2pd-desktop/`)

| Path | Purpose |
| --- | --- |
| `i2pd/` | Router NetDB, peer profiles, `.dat` destination keys, and `certificates/` |
| `i2pd/hosts.txt` | Local `.i2p` hostname mappings |
| `i2pd/addressbook/` | Addressbook subscription data |
| `logs/i2pd.log` | Live `i2pd` router log file |
| `logs/backend.log` | Go backend daemon log file |
| `browser-profile/` | Isolated persistent I2P browser profile |
| `eepsites/` | Hosted eepsite files and web roots |
| `torrents/` | Downloaded torrent payloads and metadata |
| `i2pd.pid` & `app.lock` | Process PID and single-instance lock files |

## Cache (`~/.cache/i2pd-desktop/`)

Used for transient cache artifacts and update staging.
