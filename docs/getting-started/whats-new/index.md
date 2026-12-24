# What's New (v0.2.0 – v0.2.8)<no value>

I2P Desktop has seen rapid desktop-quality improvements across the `v0.2.x` series. Every highlight below is verified directly against the [didnt1able/why2p](https://github.com/didnt1able/why2p/releases) release tags and source code.

## v0.2.8 — Persistent Browser Selection

- **Saved browser choice across tabs and restarts (PR #27):** Selecting a browser on the **Browser** screen now persists `browserId` via `/v1/desktop/settings` into `~/.config/i2pd-desktop/app.json`. Switching tabs, launching from the **Dashboard**, or restarting I2P Desktop restores your exact chosen browser instead of snapping back to the first detected entry.

## v0.2.7 — Drag-and-Drop Torrents Create & Seed

- **Drag-and-drop in Create & Seed dialog (PR #26):** The Torrents **Create** dialog (`SharePathDialog`) now accepts files and folders dragged directly from your Linux file manager, automatically detecting whether the dropped target is a single file or a directory before building the `.torrent` and seeding it over SAMv3.

## v0.2.6 — Fixed-Height Torrents Piece-Map Bar

- **Clean piece-map visualization (PR #25):** Replaced the variable-height torrent piece grid with a compact, fixed-height piece-map bar so large torrents with thousands of pieces stay crisp and never blow out the inspector layout.

## v0.2.4 – v0.2.5 — Multi-Env Browser Detection, Live Site Studio & Torrent Stability

- **Expanded Linux browser detection & launching (PR #24):** Discovers native binaries, Flatpak apps, XDG `.desktop` entries, and user-defined custom browsers (`~/.config/i2pd-desktop/browsers.json`), with support for both persistent isolated profiles and ephemeral wipe-on-exit sessions.
- **Eepsites rebuilt as a live Site Studio inspector (PR #22):** Full five-tab workspace (**Overview**, **Files & Deploy**, **Access Logs**, **Domain & Keys**, **Settings**) with live HTML preview, file editing, vanity `.i2p` hostname checks, and multi-site hosting without restarting `i2pd`.
- **Torrent shutdown race & compact overflow fixes (PR #23):** Eliminated shutdown races in the SAMv3 torrent engine and prevented layout overflow on narrower windows.

## v0.2.3 — Full Torrents Client, In-App AppImage Updater & Metrics Polish

- **Full-fledged I2P Torrents desktop client (PR #21):** Three switchable layouts (**Classic** table + bottom inspector, **Side** compact list + side inspector, and **Rail**), qBittorrent-style Copy & Export menu, drag-and-drop `.torrent`/magnet adding, sorting, search, and global bandwidth limits.
- **In-app GitHub Releases AppImage updater (PR #20):** Check, download, SHA-256 verify, replace in place, and restart directly from **Settings → Updates**.
- **Weekly upstream package update workflow (PR #19):** Automated CI check for pinned `i2pd`, Go, Flutter, and GeoIP versions in `packaging/versions.env`.
- **Metrics pagination & responsive KPI scaling (PR #17, #18):** Paginated **Profiled Peers** table (10 per page with search, tier/transport filters, and multi-column sort) plus responsive KPI rows across window sizes.

## v0.2.1 — Peer Quality Metrics, Logs Scroll Pause & Dark Mode Contrast

- **Peer Quality metrics from `i2pd` peer profiles (PR #16):** Pool score and rating, **Good / Fair / Poor / Unreachable** tier breakdown, tunnel acceptance rates, live session merge, and one-click **Clear stale profiles**.
- **Logs scroll-up auto-pause (PR #15) & sidebar cleanup (PR #14):** Scrolling up in **Logs** automatically pauses live tailing with a **Resume live logs** banner; removed the unused Logs sidebar badge and static Network Save button (PR #13).
- **Dark-mode contrast fixes (PR #12):** Improved text and status dot legibility across Dashboard, Logs, Settings, and the navigation sidebar while keeping the existing surface palette.
- **Torrent create-and-seed reliability (PR #11):** Fixed seeding races and source-file handling when creating new torrents.

## v0.2.0 — UI Polish Overhaul & Master-Detail Tunnels

- **Grouped desktop navigation & redesigned core screens (PR #10):** Organized the sidebar into **Overview**, **Routing**, **Browse**, and **Host & Share** with responsive rail collapse under 1180px width.
- **Split master-detail Tunnels inspector (PR #9):** Live SAM preset status, automatic address refresh after key generation, and raw `tunnels.conf` access.
- **Metrics countries, flags & local history (PR #3, #7):** Scrollable country list with local flags, interactive world map highlighting, and raw 24h/7d bandwidth history.
