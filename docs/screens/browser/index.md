# Browser & Proxies<no value>

The **Browser** screen (under **Browse**) lets you launch a dedicated, proxy-configured I2P browser without altering your regular daily browser profile.

![I2P Desktop Browser screen](/images/screenshots/browser.webp)

## Multi-Environment Browser Detection

Expanded in PR #24 (`v0.2.4+`), the backend (`/v1/browsers`) automatically scans your Linux desktop across four sources:

1. **Native binaries** on `PATH` (Firefox, LibreWolf, Mullvad Browser, Tor Browser, Chromium, Brave, Vivaldi, Ungoogled Chromium, etc.)
2. **Flatpak browsers** installed via system or user Flatpak remotes
3. **XDG `.desktop` entries** registered in your desktop environment
4. **Custom browsers** you add manually via `/v1/browsers/custom` (stored in `~/.config/i2pd-desktop/browsers.json`)

## Persistent Browser Selection (v0.2.8)

{{< callout context="note" title="New in v0.2.8 (PR #27)" >}}
When you pick a browser on the **Browser** screen, I2P Desktop saves its `browserId` to `~/.config/i2pd-desktop/app.json` via `/v1/desktop/settings`. Switching tabs, clicking **Open I2P Browser** from the Dashboard, or restarting the app keeps your chosen browser selected.
{{< /callout >}}

## Isolated & Ephemeral Profiles

- **Persistent I2P profile:** Keeps bookmarks and extensions isolated in `~/.local/share/i2pd-desktop/browser-profile` so they never mix with your clearnet profile.
- **Ephemeral session:** Creates a fresh temporary profile for that launch and wipes it cleanly on exit.
- **Proxy Health & Local PAC:** Run an instant proxy check (`/v1/proxy/health`) or point external apps to the local PAC file served at `http://127.0.0.1:<backend-port>/proxy.pac`.
