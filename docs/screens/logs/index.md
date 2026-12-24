# Logs<no value>

The **Logs** screen streams live output from `~/.local/share/i2pd-desktop/logs/i2pd.log` and `backend.log` over Server-Sent Events (`/v1/logs/stream`).

![I2P Desktop Logs screen](/images/screenshots/logs.webp)

## Parsed Timestamps & Filtering

- **Structured parsing:** Live `i2pd` log lines are parsed for timestamps, severity levels, and component prefixes so warnings and errors stand out immediately.
- **Search & level filters:** Narrow the stream by text query or log level without interrupting the underlying router.
- **Export & Clear:** Save a snapshot via `/v1/logs/export` or clear the current view with `/v1/logs/clear`.

## Scroll-Up Auto-Pause

Added in `v0.2.1` (PR #15), scrolling up to inspect an earlier log line **automatically pauses live auto-scrolling** so incoming messages do not yank you back to the bottom.

{{< callout context="tip" title="Resuming live tail" >}}
When paused, a **Resume live logs** banner appears. Click it (or scroll back to the bottom) to snap back to live streaming.
{{< /callout >}}
