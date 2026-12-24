# First Start<no value>

The first time you open I2P Desktop, the backend creates your XDG directories, writes secure loopback defaults to `~/.config/i2pd-desktop/i2pd.conf` and `tunnels.conf`, generates a random I2PControl password, and starts the bundled `i2pd` router.

## Step 1: Wait for Router Bootstrap

On a brand-new profile, `i2pd` reseeds from HTTPS reseed servers and discovers peers in the NetDB. Expect **2 to 5 minutes** for your first active tunnels to come online.

- Watch the status pill at the top of the [Dashboard](/docs/screens/dashboard/) move from **Starting / Bootstrapping** to **Ready**.
- Live inbound/outbound bandwidth and tunnel creation success rates populate automatically once I2PControl responds on `127.0.0.1:7650`.
- If bootstrap stalls, click **Reseed** on the [Router](/docs/screens/router/) screen or check [Logs](/docs/screens/logs/).

## Step 2: Understand Firewall & NAT States

I2P Desktop reports your router's reachability on both the **Dashboard** and **Network** screens:

| Status | Meaning | Recommended action |
| --- | --- | --- |
| **OK** | Direct inbound connections work | No action needed |
| **Firewalled** | Inbound port is blocked, but outbound tunnels still work | Normal behind strict NAT; enable UPnP, NAT-PMP, or forward your router port if you want full transit |
| **Testing** | Router is still probing external reachability | Wait 1–2 minutes after startup |
| **Error / Offline** | Network interface or routing issue | Check interface binding on [Network](/docs/screens/network/) |

## Step 3: Launch an Isolated I2P Browser

Once the router is ready, open the **Browser** screen (or click **Open I2P Browser** from the Dashboard):

1. Pick any detected browser (native Firefox/LibreWolf/Chromium/Brave, Flatpak browser, XDG-discovered browser, or a custom binary).
2. In `v0.2.8`, your selected browser is automatically saved to `~/.config/i2pd-desktop/app.json` and remembered across tab switches and app restarts.
3. Choose **Persistent I2P profile** (stored in `~/.local/share/i2pd-desktop/browser-profile`) or **Ephemeral session** (wipes the temporary profile on exit).
4. Click **Launch** — the browser opens preconfigured to use `127.0.0.1:4444` (HTTP proxy) without touching your everyday browser profile.

## Step 4: Explore .i2p Sites

Try opening a built-in entry from the [Directory](/docs/screens/directory/) screen, or visit `http://127.0.0.1:7070/` to inspect the underlying `i2pd` web console directly.
