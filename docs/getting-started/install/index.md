# Installation & Updates<no value>

I2P Desktop ships as a self-contained Linux `x86_64` AppImage (`I2PD-Desktop-x86_64.AppImage`). You do **not** need a system-installed `i2pd` package.

## Install from GitHub Releases

{{< steps >}}
{{< step >}}
**Download the latest AppImage** from the [GitHub Releases page](https://github.com/didnt1able/why2p/releases/latest) or with `curl`:

```bash
mkdir -p ~/Applications
curl -fL https://github.com/didnt1able/why2p/releases/latest/download/I2PD-Desktop-x86_64.AppImage \
  -o ~/Applications/I2PD-Desktop-x86_64.AppImage
```
{{< /step >}}

{{< step >}}
**Mark it executable** so Linux can run it directly:

```bash
chmod +x ~/Applications/I2PD-Desktop-x86_64.AppImage
```
{{< /step >}}

{{< step >}}
**Launch I2P Desktop** from your terminal or file manager:

```bash
~/Applications/I2PD-Desktop-x86_64.AppImage
```

If your distro lacks FUSE2 (`libfuse.so.2`), extract and run without FUSE using `--appimage-extract-and-run`. See [Troubleshooting](/docs/reference/troubleshooting/#appimage-fuse-errors).
{{< /step >}}
{{< /steps >}}

{{< callout context="tip" title="Keep the AppImage in a writable directory" >}}
Store `I2PD-Desktop-x86_64.AppImage` in a user-writable folder such as `~/Applications/` (not `/usr/local/bin`). That allows the built-in **Settings → Updates** updater to replace the AppImage file in place without root privileges.
{{< /callout >}}

## Desktop Integration & Autostart

Once launched, open **Settings** to configure desktop integration:

- **Start on login** writes an XDG autostart entry under `~/.config/autostart/`.
- **Minimize to tray** keeps the bundled `i2pd` router running quietly in the background when you close the window.
- **Notifications** alerts you when the router finishes bootstrapping and becomes ready.

## In-App AppImage Updater

Added in `v0.2.3`, **Settings → Updates** checks `https://api.github.com/repos/didnt1able/why2p/releases/latest` for newer `v*` releases:

1. Open **Settings** and scroll to the **Updates** card (it also checks automatically when you visit Settings).
2. If a newer version is published, review the release notes and click **Download & install**.
3. The backend downloads `I2PD-Desktop-x86_64.AppImage`, verifies its **SHA-256** checksum when provided by the release, replaces your running AppImage atomically, and prompts you to **Restart** into the new version.

{{< details "Building the AppImage from source" >}}
If you prefer to build locally, clone the repository and run the official packaging script. Requirements: Go 1.22+, Flutter Linux desktop SDK, CMake, a C++20 compiler, Boost, OpenSSL, zlib, `linuxdeploy`, and `appimagetool`.

```bash
git clone https://github.com/didnt1able/why2p.git
cd why2p
./scripts/build_appimage.sh
# Output: dist/I2PD-Desktop-x86_64.AppImage
```

Pinned upstream builder versions (`i2pd`, Go, Flutter, GeoIP month) are tracked in `packaging/versions.env`, and a weekly GitHub Actions workflow checks for upstream updates automatically.
{{< /details >}}
