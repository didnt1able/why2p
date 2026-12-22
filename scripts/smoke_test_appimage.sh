#!/usr/bin/env bash
set -euo pipefail

APPIMAGE="${1:-}"
if [[ -z "$APPIMAGE" || ! -f "$APPIMAGE" ]]; then
  echo "usage: $0 path/to/I2PD-Desktop-x86_64.AppImage" >&2
  exit 1
fi
# Resolve before changing directories. Extraction runs from a temp workdir,
# so a relative path such as dist/I2PD-Desktop-x86_64.AppImage would miss.
APPIMAGE="$(readlink -f "$APPIMAGE")"

WORKDIR="$(mktemp -d)"
cleanup() {
  for pid in "${SECOND_PID:-}" "${HOLDER_PID:-}" "${BACKEND_PID:-}"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
    fi
  done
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
"$ROOT/usr/bin/i2pd-desktop-backend" --i2pd "$ROOT/usr/bin/i2pd" --autostart=false --takeover=false --parent-pid $$ >"$READY_FILE" 2>"$WORKDIR/backend.err" &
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

echo "==> Binding smoke router ports away from any already-running I2P Desktop"
python3 - <<PY
import pathlib, socket
conf = pathlib.Path("$XDG_CONFIG_HOME/i2pd-desktop/i2pd.conf")
text = conf.read_text()
def free():
    s = socket.socket(); s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]; s.close(); return p
ports = {
    "http": free(),
    "httpproxy": free(),
    "socksproxy": free(),
    "sam": free(),
    "i2pcontrol": free(),
}
pathlib.Path("$WORKDIR/ports.txt").write_text(str(ports["httpproxy"]))
out = []
section = ""
for line in text.splitlines():
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        section = stripped[1:-1]
        out.append(line)
        continue
    key = stripped.split("=", 1)[0].strip() if "=" in stripped else ""
    if section in ports and key == "port":
        out.append(f"port = {ports[section]}")
        continue
    if section == "sam" and key == "portudp":
        out.append(f"portudp = {free()}")
        continue
    out.append(line)
conf.write_text("\n".join(out) + "\n")
print("smoke ports", ports)
PY
HTTPPROXY_PORT="$(cat "$WORKDIR/ports.txt")"
curl -fsS -H "Authorization: Bearer $TOKEN" -X POST "http://$ADDR/v1/router/start" >/dev/null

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
python3 - <<PY
import pathlib
text = pathlib.Path("/proc/$I2PD_PID/limits").read_text()
for line in text.splitlines():
    if line.startswith("Max open files"):
        soft, hard = line.split()[3], line.split()[4]
        print("i2pd nofile", soft, hard)
        if soft != "unlimited" and hard not in ("1024", "unlimited") and int(soft) <= 1024:
            raise SystemExit("i2pd soft open-file limit is still 1024")
        if soft != "unlimited" and hard == "unlimited" and int(soft) <= 1024:
            raise SystemExit("i2pd soft open-file limit is still 1024")
        break
else:
    raise SystemExit("could not read i2pd open-file limit")
PY

echo "==> Replace-on-launch inside an isolated data dir"
REPLACE="$WORKDIR/replace"
mkdir -p "$REPLACE/config" "$REPLACE/data" "$REPLACE/cache"
XDG_CONFIG_HOME="$REPLACE/config" \
XDG_DATA_HOME="$REPLACE/data" \
XDG_CACHE_HOME="$REPLACE/cache" \
  "$ROOT/usr/bin/i2pd-desktop-backend" --i2pd "$ROOT/usr/bin/i2pd" --autostart=false --takeover=false --parent-pid $$ >"$REPLACE/ready.txt" 2>"$REPLACE/holder.err" &
HOLDER_PID=$!
for i in $(seq 1 40); do
  if grep -q I2PD_DESKTOP_READY "$REPLACE/ready.txt" 2>/dev/null; then
    break
  fi
  sleep 0.25
done
if ! grep -q I2PD_DESKTOP_READY "$REPLACE/ready.txt"; then
  echo "holder backend did not become ready" >&2
  cat "$REPLACE/holder.err" >&2 || true
  exit 1
fi
if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
  echo "holder startup stopped the primary smoke backend" >&2
  exit 1
fi
XDG_CONFIG_HOME="$REPLACE/config" \
XDG_DATA_HOME="$REPLACE/data" \
XDG_CACHE_HOME="$REPLACE/cache" \
I2PD_DESKTOP_REPLACE_SCOPE=xdg \
  "$ROOT/usr/bin/i2pd-desktop-backend" --i2pd "$ROOT/usr/bin/i2pd" --autostart=false --parent-pid $$ >"$REPLACE/second.txt" 2>"$REPLACE/second.err" &
SECOND_PID=$!
for i in $(seq 1 50); do
  holder_gone=0
  if ! kill -0 "$HOLDER_PID" 2>/dev/null; then
    holder_gone=1
  fi
  if [[ "$holder_gone" -eq 1 ]] && grep -q I2PD_DESKTOP_READY "$REPLACE/second.txt" 2>/dev/null; then
    break
  fi
  sleep 0.25
done
if kill -0 "$HOLDER_PID" 2>/dev/null; then
  echo "replacement launch did not stop the previous backend" >&2
  cat "$REPLACE/second.err" >&2 || true
  exit 1
fi
if ! grep -q I2PD_DESKTOP_READY "$REPLACE/second.txt"; then
  echo "replacement backend did not become ready" >&2
  cat "$REPLACE/second.err" >&2 || true
  exit 1
fi
if ! kill -0 "$BACKEND_PID" 2>/dev/null; then
  echo "replacement launch stopped the primary smoke backend" >&2
  exit 1
fi
kill -TERM "$SECOND_PID" 2>/dev/null || true
wait "$SECOND_PID" 2>/dev/null || true
SECOND_PID=""

echo "==> Interfaces + status"
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/interfaces" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["interfaces"], d; print("interfaces", len(d["interfaces"]))'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" | python3 -c 'import json,sys; d=json.load(sys.stdin); print("state", d["process"]["state"], "ifname", d["config"].get("ifname",""))'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/metrics" | python3 -c '
import json,sys
d=json.load(sys.stdin)
for key in ("downloadedAvailable","uploadedAvailable","bandwidthAvailable","lifetimePeersAvailable","countriesAvailable","countries","sources","bandwidthHistory1h","bandwidthHistory24h","bandwidthHistory7d","tunnelSuccessTrend","activeCountries"):
    assert key in d, d
assert isinstance(d["countries"], list), d
assert isinstance(d["bandwidthHistory1h"], list), d
assert "18.4" not in json.dumps(d)
assert "2,914" not in json.dumps(d)
if d["downloadedAvailable"]:
    assert isinstance(d["downloadedBytes"], int) and d["downloadedBytes"] >= 0, d
    assert d["bandwidthBytes"] == d["downloadedBytes"] + d["uploadedBytes"], d
print("metrics", "downloaded", d["downloadedAvailable"], "peers", d["lifetimePeersAvailable"], "countries", d["countriesAvailable"], "geo", d.get("geoDatabase"))
'
echo "==> I2PControl RouterInfo Token log"
CONTROL_OK=0
for i in $(seq 1 40); do
  STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" || true)"
  if python3 -c 'import json,sys; d=json.loads(sys.argv[1]); raise SystemExit(0 if d.get("controlOk") else 1)' "$STATUS"; then
    CONTROL_OK=1
    break
  fi
  sleep 0.25
done
if [[ "$CONTROL_OK" -ne 1 ]]; then
  echo "I2PControl did not become ready" >&2
  echo "$STATUS" >&2
  tail -n 80 "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log" >&2 || true
  exit 1
fi
for i in 1 2 3 4; do
  curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status" >/dev/null
done
if grep -q "unknown request Token" "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log"; then
  echo "i2pd.log still reports unknown request Token" >&2
  grep "unknown request Token" "$XDG_DATA_HOME/i2pd-desktop/logs/i2pd.log" >&2 || true
  exit 1
fi
curl -fsS "http://$ADDR/proxy.pac" | grep -q "127.0.0.1:${HTTPPROXY_PORT}"

echo "==> Hub directory, presets, diagnostics, backup"
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/directory" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert any(s["host"]=="stats.i2p" for s in d["sites"]), d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/presets/tunnels" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert len(d["presets"])>=6, d'
curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"id":"stealth"}' "http://$ADDR/v1/presets/performance" >/dev/null
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/config" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert str(d.get("bandwidth"))=="256", d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/network/diagnostics" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "route" in d, d; assert d.get("netStatus") not in ("", "Unknown"), d; r=d.get("reachability") or {}; assert r.get("label") not in ("", "Unknown"), d; assert r.get("explanation"), d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/tunnels/live" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "tunnels" in d and d.get("source"), d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/api/torrents" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "torrents" in d and "downloadDir" in d, d'
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/network/natpmp" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d.get("enabled") is False, d'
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
# Performance presets and backup restore can restart i2pd. Record the pid
# after those steps so the eepsite checks catch only an eepsite restart.
STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status")"
I2PD_PID="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["process"]["pid"])' "$STATUS")"
echo "i2pd pid before eepsites $I2PD_PID"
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
python3 - <<PY
import pathlib
text = pathlib.Path("$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf").read_text()
section = ""
fields = {}
for line in text.splitlines():
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if section == "eepsite-smoke-site":
            break
        section = stripped[1:-1]
        fields = {}
        continue
    if section == "eepsite-smoke-site" and "=" in stripped:
        key, value = stripped.split("=", 1)
        fields[key.strip()] = value.strip()
assert fields.get("type") == "http", fields
assert fields.get("host") == "127.0.0.1", fields
assert fields.get("address") == "127.0.0.1", fields
assert fields.get("destination") == "$B32", fields
print("eepsite tunnel", fields)
PY
# i2pd reloads tunnels when the eepsite is wired; wait for it to load the generated key.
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

echo "==> Second eepsite stays independent"
SITE2_JSON="$(curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Smoke Two","mode":"static","generateKey":true,"start":true}' "http://$ADDR/v1/eepsites")"
LOCAL_URL2="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["localUrl"])' "$SITE2_JSON")"
SITE2_ID="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["id"])' "$SITE2_JSON")"
curl -fsS "$LOCAL_URL" | grep -q "Welcome to your eepsite"
curl -fsS "$LOCAL_URL2" | grep -q "Welcome to your eepsite"
grep -q "eepsite-smoke-site" "$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf"
grep -q "eepsite-smoke-two" "$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf"
B32_TWO="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["b32"])' "$SITE2_JSON")"
python3 - <<PY
import pathlib
text = pathlib.Path("$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf").read_text()
want = {
    "eepsite-smoke-site": "$B32",
    "eepsite-smoke-two": "$B32_TWO",
}
section = ""
fields = {}
found = {}
for line in text.splitlines() + ["[end]"]:
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if section in want:
            found[section] = fields
        section = stripped[1:-1]
        fields = {}
        continue
    if section in want and "=" in stripped:
        key, value = stripped.split("=", 1)
        fields[key.strip()] = value.strip()
for name, dest in want.items():
    got = found.get(name) or {}
    assert got.get("destination") == dest, (name, got, dest)
    assert got.get("address") == "127.0.0.1", (name, got)
print("eepsite destinations", found)
PY
STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status")"
PID_BOTH="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["process"]["pid"])' "$STATUS")"
if [[ "$PID_BOTH" != "$I2PD_PID" ]]; then
  echo "starting a second eepsite restarted i2pd ($I2PD_PID -> $PID_BOTH)" >&2
  exit 1
fi
curl -fsS -H "Authorization: Bearer $TOKEN" -X POST "http://$ADDR/v1/eepsites/stop?id=$SITE2_ID" >/dev/null
curl -fsS "$LOCAL_URL" | grep -q "Welcome to your eepsite"
STATUS="$(curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/status")"
PID_AFTER="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["process"]["pid"])' "$STATUS")"
if [[ "$PID_AFTER" != "$I2PD_PID" ]]; then
  echo "stopping one eepsite restarted i2pd ($I2PD_PID -> $PID_AFTER)" >&2
  exit 1
fi
if curl -fsS --max-time 1 "$LOCAL_URL2" >/dev/null 2>&1; then
  echo "stopped eepsite local server still running" >&2
  exit 1
fi
grep -q "eepsite-smoke-site" "$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf"
if grep -q "eepsite-smoke-two" "$XDG_CONFIG_HOME/i2pd-desktop/tunnels.conf"; then
  echo "stopped eepsite tunnel still published" >&2
  exit 1
fi
curl -fsS -H "Authorization: Bearer $TOKEN" "http://$ADDR/v1/eepsites" | python3 -c 'import json,sys; d=json.load(sys.stdin); sites={s["id"]: s for s in d["sites"]}; assert sites["smoke-site"]["running"] is True, d; assert sites["smoke-two"]["running"] is False, d'

echo "==> Waiting for i2pd after eepsite tunnel reload"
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
