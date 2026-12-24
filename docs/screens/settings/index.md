# Settings & Updater<no value>

The **Settings** screen controls desktop appearance, the in-app AppImage updater, tray/autostart behavior, SOCKS outproxy toggles, and encrypted backups.

![I2P Desktop Settings screen](/images/screenshots/settings.webp)

## Updates (In-App AppImage Updater)

Added in `v0.2.3` (PR #20), the **Updates** section communicates with `/v1/update/check`, `/v1/update/status`, `/v1/update/install`, and `/v1/update/restart`:

- Automatically checks `https://api.github.com/repos/didnt1able/why2p/releases/latest` when you open Settings (or on demand via **Check for updates**).
- Displays current version, latest release tag, release notes, and download progress.
- Verifies the downloaded `I2PD-Desktop-x86_64.AppImage` against its **SHA-256** digest before swapping the file on disk and prompting to **Restart**.

## Appearance & Dark Mode

- **Theme Mode:** Choose **System**, **Light**, or **Dark** (`themeMode` in `app.json`). Dark mode received a full contrast overhaul in `v0.2.1` (PR #12).
- **Accent Color:** Pick from built-in accent palettes (`teal` default).

## Desktop Behavior & Encrypted Backups

- **Minimize to tray / Notifications / Start on login:** Persisted in `~/.config/i2pd-desktop/app.json`.
- **Encrypted Backup & Restore (`/v1/backup/export`, `/v1/backup/restore`):** Export an encrypted archive containing your `.dat` destination keys, `i2pd.conf`, `tunnels.conf`, addressbook files, and eepsites so you can migrate machines safely.
