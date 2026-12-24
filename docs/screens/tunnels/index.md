# Tunnels<no value>

The **Tunnels** screen manages `~/.config/i2pd-desktop/tunnels.conf` and shows live tunnel destinations running inside `i2pd`.

![I2P Desktop Tunnels screen](/images/screenshots/tunnels.webp)

## Master-Detail Inspector

Redesigned in `v0.2.0` (PR #9) as a split master-detail workspace:

- **Tunnel list & detail pane:** Browse client and server tunnels on the left and inspect ports, destinations, `.dat` keys, and live `.b32.i2p` addresses on the right.
- **Automatic address refresh:** Newly generated destination keys automatically refresh to display their `.b32.i2p` address without manual reloads.
- **Tunnel presets (`/v1/presets/tunnels`):** Quickly scaffold common tunnels, with live **SAM preset status** reflecting whether SAMv3 (`127.0.0.1:7656`) is currently enabled.
- **Raw `tunnels.conf` editor:** Jump straight to raw INI editing (`/v1/tunnels/raw`) whenever you need advanced `i2pd` tunnel options.
