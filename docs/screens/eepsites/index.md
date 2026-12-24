# Eepsites & Site Studio<no value>

Rebuilt in PR #22 (`v0.2.4+`), the **Eepsites** screen is a full **Live Site Studio** for creating, editing, previewing, and hosting multiple `.b32.i2p` websites simultaneously — **without restarting `i2pd`** when starting or stopping individual sites.

![I2P Desktop Eepsites Site Studio](/images/screenshots/eepsites.webp)

{{< callout context="note" title="Data & configuration" >}}
Site metadata is stored in `~/.config/i2pd-desktop/eepsites.json`, while site files and static content live under `~/.local/share/i2pd-desktop/eepsites/`. Each site's `.b32.i2p` address is automatically written into its tunnel destination.
{{< /callout >}}

## Five-Tab Site Studio Inspector

Select any eepsite to open its five-tab studio workspace:

1. **Overview** — Start/stop controls, live health check (`/v1/eepsites/health`), `.b32.i2p` address, request statistics, and quick open in your I2P browser.
2. **Files & Deploy** — Edit HTML/CSS/asset files in place with a **live `SitePreview`**, rebuild static bundles (`/v1/eepsites/rebuild`), and deploy updates (`/v1/eepsites/deploy`).
3. **Access Logs** — Live stream of incoming eepsite HTTP requests (`/v1/eepsites/live`) with pause and clear controls (`/v1/eepsites/logs/clear`).
4. **Domain & Keys** — Inspect `.dat` destination keys and run **Vanity `.i2p` hostname** availability checks (`/v1/eepsites/vanity`).
5. **Settings** — Configure site ports, serving root, and tunnel behavior.
