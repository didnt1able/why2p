#!/usr/bin/env bash
# Confirm an AppImage carries GitHub zsync update information and that the
# companion .zsync file matches the AppImage bytes.
set -euo pipefail

APPIMAGE="${1:-}"
if [[ -z "$APPIMAGE" || ! -f "$APPIMAGE" ]]; then
  echo "usage: $0 path/to/I2PD-Desktop-x86_64.AppImage" >&2
  exit 1
fi
APPIMAGE="$(readlink -f "$APPIMAGE")"
ZSYNC="${2:-$APPIMAGE.zsync}"
UPDATE_INFORMATION="gh-releases-zsync|didnt1able|why2p|latest|I2PD-Desktop-x86_64.AppImage.zsync"

need() { command -v "$1" >/dev/null || { echo "missing $1" >&2; exit 1; }; }
need readelf
need python3
need sha1sum

if [[ ! -s "$ZSYNC" ]]; then
  echo "missing zsync file: $ZSYNC" >&2
  exit 1
fi

echo "==> .upd_info"
UPD_INFO="$(readelf --string-dump=.upd_info --wide "$APPIMAGE" || true)"
printf '%s\n' "$UPD_INFO"
if ! printf '%s\n' "$UPD_INFO" | grep -Fq "$UPDATE_INFORMATION"; then
  echo "AppImage .upd_info is missing $UPDATE_INFORMATION" >&2
  exit 1
fi

echo "==> zsync header"
python3 - "$APPIMAGE" "$ZSYNC" <<'PY'
import hashlib
import pathlib
import sys

appimage = pathlib.Path(sys.argv[1])
zsync = pathlib.Path(sys.argv[2])
header = zsync.read_bytes().split(b"\n\n", 1)[0].decode("utf-8", "replace")
print(header)
fields = {}
for line in header.splitlines():
    if ":" not in line:
        continue
    key, value = line.split(":", 1)
    fields[key.strip()] = value.strip()

url = fields.get("URL", "")
filename = fields.get("Filename", "")
sha1 = fields.get("SHA-1", "").lower()
if url not in ("I2PD-Desktop-x86_64.AppImage", appimage.name):
    raise SystemExit(f"zsync URL should be the AppImage filename, got {url!r}")
if filename and filename not in ("I2PD-Desktop-x86_64.AppImage", appimage.name):
    raise SystemExit(f"zsync Filename should stay unversioned, got {filename!r}")
digest = hashlib.sha1(appimage.read_bytes()).hexdigest()
if sha1 != digest:
    raise SystemExit(f"zsync SHA-1 {sha1} does not match AppImage {digest}")
print("zsync SHA-1 matches AppImage")
PY

if command -v zsync >/dev/null 2>&1; then
  echo "==> Reconstruct AppImage with zsync"
  WORKDIR="$(mktemp -d)"
  cleanup() { rm -rf "$WORKDIR"; }
  trap cleanup EXIT
  cp "$APPIMAGE" "$WORKDIR/I2PD-Desktop-x86_64.AppImage"
  cp "$ZSYNC" "$WORKDIR/I2PD-Desktop-x86_64.AppImage.zsync"
  python3 - "$WORKDIR" <<'PY' &
import http.server
import os
import socketserver
import sys

os.chdir(sys.argv[1])

class RangeHandler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Accept-Ranges", "bytes")
        super().end_headers()

    def send_head(self):
        path = self.translate_path(self.path)
        if os.path.isdir(path) or not os.path.exists(path):
            return super().send_head()
        rng = self.headers.get("Range")
        if not rng or not rng.startswith("bytes="):
            return super().send_head()
        size = os.path.getsize(path)
        spec = rng.split("=", 1)[1]
        start_s, _, end_s = spec.partition("-")
        start = int(start_s) if start_s else 0
        end = int(end_s) if end_s else size - 1
        end = min(end, size - 1)
        if start > end or start >= size:
            self.send_error(416, "Requested Range Not Satisfiable")
            return None
        f = open(path, "rb")
        f.seek(start)
        self.range = (start, end)
        self.send_response(206)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        return f

    def copyfile(self, source, outputfile):
        rng = getattr(self, "range", None)
        if not rng:
            return super().copyfile(source, outputfile)
        start, end = rng
        remaining = end - start + 1
        while remaining > 0:
            chunk = source.read(min(64 * 1024, remaining))
            if not chunk:
                break
            outputfile.write(chunk)
            remaining -= len(chunk)

with socketserver.TCPServer(("127.0.0.1", 0), RangeHandler) as httpd:
    port = httpd.server_address[1]
    pathlib_port = __import__("pathlib").Path(sys.argv[1]) / "port"
    pathlib_port.write_text(str(port), encoding="utf-8")
    httpd.serve_forever()
PY
  SERVER_PID=$!
  for i in $(seq 1 40); do
    if [[ -s "$WORKDIR/port" ]]; then
      break
    fi
    sleep 0.1
  done
  PORT="$(cat "$WORKDIR/port")"
  # Seed from a short prefix so zsync has to fetch the missing blocks.
  head -c 65536 "$APPIMAGE" > "$WORKDIR/seed.AppImage"
  (
    cd "$WORKDIR"
    zsync -i seed.AppImage -o reconstructed.AppImage "http://127.0.0.1:${PORT}/I2PD-Desktop-x86_64.AppImage.zsync"
  )
  kill "$SERVER_PID" 2>/dev/null || true
  wait "$SERVER_PID" 2>/dev/null || true
  if ! cmp -s "$APPIMAGE" "$WORKDIR/reconstructed.AppImage"; then
    echo "zsync reconstruction did not match the AppImage" >&2
    exit 1
  fi
  echo "zsync reconstructed the AppImage"
else
  echo "zsync client not installed; skipped reconstruction check"
fi

echo "UPDATEINFO_OK"
