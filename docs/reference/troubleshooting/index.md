# Troubleshooting<no value>

## AppImage FUSE Errors

If launching `I2PD-Desktop-x86_64.AppImage` fails with `dlopen(): error loading libfuse.so.2` (common on newer Ubuntu, Fedora, and immutable Linux distros like Bazzite):

```bash
./I2PD-Desktop-x86_64.AppImage --appimage-extract-and-run
```

Alternatively, install your distribution's FUSE2 compatibility library (`fuse` / `libfuse2`).

## Slow Bootstrap or Zero Peers

- Wait 2–5 minutes on a brand-new install for HTTPS reseed and initial tunnel construction.
- Open **Router** and click **Reseed** to re-trigger HTTPS reseed manually.
- Check **Logs** (scroll up to auto-pause) for DNS or TLS reseed errors.
- If your system clock is skewed by more than a few seconds, sync NTP (`timedatectl status`) — I2P requires accurate system time.

## Firewalled / NAT Status

Showing **Firewalled** does **not** prevent browsing `.i2p` sites or using torrents, though direct inbound reachability improves tunnel reliability:

- Ensure **UPnP** is enabled on **Network** and supported by your LAN router.
- If running over a VPN that supports NAT-PMP, enable **NAT-PMP** on **Network** and set your VPN gateway.

## VPN Interface Binding Issues

- Open **Network** and confirm the selected interface (`ifname`) matches an active UP interface (for example `proton0` or `wg0`).
- Check the live **Route Diagnostics** panel at the bottom of the Network screen.
- If your VPN disconnects while bound to that interface, `i2pd` will intentionally stop routing over your clearnet interface until the VPN reconnects.

## Browser Won't Open or Loads Clearnet

- Open **Browser** and click **Test Proxy** (`/v1/proxy/health`) to confirm `127.0.0.1:4444` is reachable.
- On immutable or Flatpak-heavy desktops, ensure your chosen browser is listed under **Browser** — if it lives in a non-standard path, add it as a **Custom browser** (saved to `~/.config/i2pd-desktop/browsers.json`).
- Verify your preferred browser is selected (in `v0.2.8` this persists automatically across restarts).

## In-App Updater Cannot Replace AppImage

- `Settings → Updates` requires the running AppImage file to be writable by your user account. Move `I2PD-Desktop-x86_64.AppImage` into `~/Applications/` rather than a root-owned directory.
- If you launched an extracted `AppRun` directory instead of the `.AppImage` binary, `canSelfUpdate` will be false — download the latest `.AppImage` directly from [GitHub Releases](https://github.com/didnt1able/why2p/releases/latest).
