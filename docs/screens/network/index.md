# Network & Interface<no value>

The **Network** screen (under **Routing**) controls how `i2pd` connects to your host network interfaces, VPN tunnels, and firewall/NAT traversal.

![I2P Desktop Network screen](/images/screenshots/network.webp)

## Interface & VPN Binding

- **Interface picker (`/v1/interfaces`):** Detects active Linux network interfaces (Ethernet, Wi-Fi, WireGuard/OpenVPN interfaces such as `proton0` or `wg0`) and lets you bind `i2pd` (`ifname`) directly to a chosen interface.
- **Route diagnostics (`/v1/network/diagnostics`):** Automatically refreshes whenever you open the Network screen so you can verify default routes and outbound interface reachability.
- **IPv4 / IPv6 & Bandwidth:** Toggle IPv4/IPv6, set your bandwidth tier (`L`, `O`, `P`, `X`), and configure participating transit share (`0–100%` or `notransit`).

## UPnP & NAT-PMP Port Mapping

- **UPnP:** Enabled by default (`upnp.name = I2P Desktop`) for automatic router port forwarding.
- **NAT-PMP (`/v1/network/natpmp`):** Useful with VPN providers that support NAT-PMP port forwarding (configurable gateway stored in `app.json`).

## Save Banner Behavior

Since `v0.2.1` (PR #13), the redundant static "Save & restart" button was removed. Whenever you modify network settings, a clean contextual **Save & apply** banner appears at the top so changes are applied explicitly and predictably.
