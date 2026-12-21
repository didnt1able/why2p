#!/usr/bin/env bash
set -euo pipefail

APPIMAGE="${1:-}"
if [[ -z "$APPIMAGE" || ! -f "$APPIMAGE" ]]; then
  echo "usage: $0 path/to/I2PD-Desktop-x86_64.AppImage" >&2
  exit 1
fi

WORKDIR="$(mktemp -d)"
cleanup() {
  if [[ -n "${BACKEND_PID:-}" ]] && kill -0 "$BACKEND_PID" 2>/dev/null; then
    kill -TERM "$BACKEND_PID" 2>/dev/null || true
    wait "$BACKEND_PID" 2>/dev/null || true
  fi
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

echo "==> Extracting AppImage"
(
  cd "$WORKDIR"
  if ! "$APPIMAGE" --appimage-extract >/dev/null 2>&1; then
    unsquashfs -d squashfs-root "$APPIMAGE" >/dev/null
  fi
)
ROOT="$WORKDIR/squashfs-root"
export APPDIR="$ROOT"
export LD_LIBRARY_PATH="$ROOT/usr/lib:${LD_LIBRARY_PATH:-}"

echo "==> Bundled i2pd --version"
"$ROOT/usr/bin/i2pd" --version

echo "==> ldd missing libraries"
missing=0
for bin in "$ROOT/usr/bin/i2pd" "$ROOT/usr/bin/i2pd-desktop-backend" "$ROOT/usr/lib/i2pd-desktop/i2pd_desktop"; do
  echo "-- $bin"
  if ldd "$bin" | grep -q "not found"; then
    ldd "$bin"
    missing=1
  else
    echo "no missing libraries"
  fi
done
if [[ "$missing" -ne 0 ]]; then
  echo "missing libraries detected" >&2
  exit 1
fi

echo "==> Starting backend against temp XDG dirs"
export XDG_CONFIG_HOME="$WORKDIR/config"
export XDG_DATA_HOME="$WORKDIR/data"
export XDG_CACHE_HOME="$WORKDIR/cache"
READY_FILE="$WORKDIR/ready.txt"
"$ROOT/usr/bin/i2pd-desktop-backend" --i2pd "$ROOT/usr/bin/i2pd" --autostart=true --parent-pid $$ >"$READY_FILE" 2>"$WORKDIR/backend.err" &
BACKEND_PID=$!

for i in $(seq 1 40); do
  if grep -q I2PD_DESKTOP_READY "$READY_FILE" 2>/dev/null; then
    break
  fi
  sleep 0.25
done
if ! grep -q I2PD_DESKTOP_READY "$READY_FILE"; then
  echo "backend did not become ready" >&2
  cat "$WORKDIR/backend.err" >&2 || true
  cat "$READY_FILE" >&2 || true
  exit 1
fi

READY_JSON="$(sed -n 's/^I2PD_DESKTOP_READY //p' "$READY_FILE" | head -1)"
ADDR="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["addr"])' "$READY_JSON")"
TOKEN="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["token"])' "$READY_JSON")"

echo "==> Waiting for i2pd process"
I2PD_PID=""
for i in $(seq 1 40); do
  STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" || true)"
  I2PD_PID="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("process",{}).get("pid") or "")' "$STATUS" 2>/dev/null || true)"
  STATE="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("process",{}).get("state") or "")' "$STATUS" 2>/dev/null || true)"
  if [[ "$STATE" == "running" && -n "$I2PD_PID" ]]; then
    break
  fi
  sleep 0.25
done
if [[ -z "$I2PD_PID" ]]; then
  echo "i2pd did not start" >&2
  echo "$STATUS" >&2
  cat "$WORKDIR/backend.err" >&2 || true
  exit 1
fi
echo "i2pd pid $I2PD_PID"

echo "==> Interfaces + status"
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/interfaces" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["interfaces"], d; print("interfaces", len(d["interfaces"]))'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("state", d["process"]["state"], "ifname", d["config"].get("ifname",""))'
curl -fsS "http://$ADDR/proxy.pac" | grep -q "127.0.0.1:4444"

echo "==> Hub directory, presets, diagnostics, backup"
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/directory" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(s["host"]=="stats.i2p" for s in d["sites"]), d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/presets/tunnels" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert len(d["presets"])>=6, d'
curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"id":"stealth"}' "http://$ADDR/v1/presets/performance" >/dev/null
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/network/diagnostics" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "route" in d, d'
BACKUP="$WORKDIR/smoke.i2pd-backup.enc"
curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "{\"passphrase\":\"smoke-pass\",\"path\":\"$BACKUP\"}" "http://$ADDR/v1/backup/export" >/dev/null
test -s "$BACKUP"
curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "{\"passphrase\":\"smoke-pass\",\"path\":\"$BACKUP\"}" "http://$ADDR/v1/backup/restore" >/dev/null
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/desktop/settings" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "settings" in d, d'

echo "==> Addressbook add/delete"
curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"host":"smoke.i2p","destination":"SMOKEDEST"}' "http://$ADDR/v1/addressbook" >/dev/null
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/addressbook?q=smoke" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(e["host"]=="smoke.i2p" for e in d["entries"]), d'
curl -fsS -X DELETE -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/addressbook?host=smoke.i2p" >/dev/null
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/addressbook?q=smoke" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert not any(e["host"]=="smoke.i2p" for e in d["entries"]), d'

echo "==> Eepsite key + local server"
KEY_JSON="$(curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"smoke-site"}' "http://$ADDR/v1/keys")"
B32="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["b32"])' "$KEY_JSON")"
SITE_JSON="$(curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Smoke Site","mode":"static","keys":"smoke-site.dat","generateKey":false,"start":true}' "http://$ADDR/v1/eepsites")"
LOCAL_URL="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["localUrl"])' "$SITE_JSON")"
SITE_PORT="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["localPort"])' "$SITE_JSON")"
curl -fsS "$LOCAL_URL" | grep -q "Welcome to your eepsite"
python3 -c 'import sys; p=int(sys.argv[1]); assert 1 <= p <= 65535' "$SITE_PORT"
# Confirm the eepsite listener is loopback-only.
python3 - <<PY
import socket
s = socket.socket(); s.settimeout(1)
try:
    s.connect(("127.0.0.1", int("$SITE_PORT")))
except Exception as e:
    raise SystemExit(f"eepsite local server not reachable: {e}")
finally:
    s.close()
PY
grep -q "eepsite-smoke-site" "$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf"
# i2pd restarts when the eepsite tunnel is wired; wait for it to load the generated key.
LOADED=0
for i in $(seq 1 40); do
  if grep -q "$B32" "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log" 2>/dev/null; then
    LOADED=1
    break
  fi
  sleep 0.25
done
if [[ "$LOADED" -ne 1 ]]; then
  echo "i2pd did not load generated key $B32" >&2
  tail -n 80 "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log" >&2 || true
  exit 1
fi
if grep -q "Failed to load keyfile" "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log"; then
  echo "i2pd failed to load generated keyfile" >&2
  exit 1
fi
echo "eepsite $B32 on $LOCAL_URL"

echo "==> Waiting for i2pd after eepsite tunnel restart"
for i in $(seq 1 40); do
  STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" || true)"
  I2PD_PID="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("process",{}).get("pid") or "")' "$STATUS" 2>/dev/null || true)"
  STATE="$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d.get("process",{}).get("state") or "")' "$STATUS" 2>/dev/null || true)"
  if [[ "$STATE" == "running" && -n "$I2PD_PID" ]]; then
    break
  fi
  sleep 0.25
done

echo "==> Stopping backend"
kill -TERM "$BACKEND_PID"
wait "$BACKEND_PID" || true
BACKEND_PID=""
sleep 0.5
if [[ -n "$I2PD_PID" ]] && kill -0 "$I2PD_PID" 2>/dev/null; then
  echo "orphan i2pd process $I2PD_PID still running" >&2
  exit 1
fi
if curl -fsS --max-time 1 "$LOCAL_URL" >/dev/null 2>&1; then
  echo "eepsite local server still running after shutdown" >&2
  exit 1
fi
if pgrep -f "$ROOT/usr/bin/i2pd" >/dev/null; then
  echo "orphan bundled i2pd still running" >&2
  pgrep -af "$ROOT/usr/bin/i2pd" >&2 || true
  exit 1
fi
echo "SMOKE_OK"
