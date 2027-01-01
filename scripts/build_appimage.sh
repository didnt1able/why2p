#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APPDIR="$DIST/AppDir"
TOOLS="${APPIMAGE_TOOLS:-/opt/appimage-tools}"
JOBS="${JOBS:-$(nproc)}"

load_versions() {
  local file="$ROOT/packaging/versions.env"
  [[ -f "$file" ]] || return 0
  local line key val
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[A-Z0-9_]+= ]] || continue
    key="${line%%=*}"
    val="${line#*=}"
    if [[ -z "${!key:-}" ]]; then
      printf -v "$key" '%s' "$val"
      export "$key"
    fi
  done < "$file"
}
load_versions

I2PD_VERSION="${I2PD_VERSION:-3.0.0.1}"
GEOIP_MONTH="${GEOIP_MONTH:-2026-12}"

need() { command -v "$1" >/dev/null || { echo "missing $1" >&2; exit 1; }; }
need go
need cmake
need g++
need python3

export PATH="${FLUTTER_ROOT:-/opt/flutter}/bin:$PATH"
need flutter

mkdir -p "$DIST" "$ROOT/third_party/i2pd" "$TOOLS"

echo "==> Building i2pd $I2PD_VERSION"
I2PD_PATCHLEVEL="i2pcontrol-skip-token-1"
I2PD_STAMP="$I2PD_VERSION $I2PD_PATCHLEVEL"
if [[ ! -x "$ROOT/third_party/i2pd/i2pd" || "$(cat "$ROOT/third_party/i2pd/PATCHLEVEL" 2>/dev/null || true)" != "$I2PD_STAMP" ]]; then
  SRC="$DIST/i2pd-src"
  if [[ ! -d "$SRC/.git" ]]; then
    rm -rf "$SRC"
    git clone --depth 1 --branch "$I2PD_VERSION" https://github.com/PurpleI2P/i2pd.git "$SRC" \
      || git clone --depth 1 --branch 3.0.0 https://github.com/PurpleI2P/i2pd.git "$SRC"
  fi
  if ! grep -q 'auth field, not a RouterInfo key' "$SRC/daemon/I2PControlHandlers.cpp"; then
    patch -p1 -d "$SRC" < "$ROOT/patches/i2pd-i2pcontrol-skip-token.patch"
  fi
  cmake -S "$SRC/build" -B "$DIST/i2pd-build" \
    -DCMAKE_BUILD_TYPE=Release -DWITH_UPNP=ON -DWITH_LIBRARY=OFF -DWITH_BINARY=ON -DWITH_TORRENTS=OFF
  cmake --build "$DIST/i2pd-build" -j"$JOBS"
  install -m 755 "$DIST/i2pd-build/i2pd" "$ROOT/third_party/i2pd/i2pd"
  echo "$I2PD_STAMP" > "$ROOT/third_party/i2pd/PATCHLEVEL"
  mkdir -p "$ROOT/third_party/i2pd/certificates"
  cp -a "$SRC/contrib/certificates/." "$ROOT/third_party/i2pd/certificates/"
fi
if [[ ! -d "$ROOT/third_party/i2pd/certificates/reseed" ]]; then
  SRC="$DIST/i2pd-src"
  if [[ ! -d "$SRC/contrib/certificates" ]]; then
    rm -rf "$SRC"
    git clone --depth 1 --branch "$I2PD_VERSION" https://github.com/PurpleI2P/i2pd.git "$SRC" \
      || git clone --depth 1 --branch 3.0.0 https://github.com/PurpleI2P/i2pd.git "$SRC"
  fi
  mkdir -p "$ROOT/third_party/i2pd/certificates"
  cp -a "$SRC/contrib/certificates/." "$ROOT/third_party/i2pd/certificates/"
fi

echo "==> Fetching DB-IP Country Lite for local peer country lookup"
GEOIP_DIR="$ROOT/third_party/geoip"
GEOIP_DB="$GEOIP_DIR/dbip-country-lite.mmdb"
mkdir -p "$GEOIP_DIR"
GEOIP_STAMP="$GEOIP_DIR/MONTH"
if [[ ! -s "$GEOIP_DB" || "$(cat "$GEOIP_STAMP" 2>/dev/null || true)" != "$GEOIP_MONTH" ]]; then
  curl -fL --retry 4 -o "$GEOIP_DIR/dbip-country-lite.mmdb.gz" \
    "https://download.db-ip.com/free/dbip-country-lite-${GEOIP_MONTH}.mmdb.gz"
  gzip -dc "$GEOIP_DIR/dbip-country-lite.mmdb.gz" > "$GEOIP_DB"
  rm -f "$GEOIP_DIR/dbip-country-lite.mmdb.gz"
  printf '%s\n' "$GEOIP_MONTH" > "$GEOIP_STAMP"
fi
if [[ ! -s "$GEOIP_DB" ]]; then
  echo "country database missing: $GEOIP_DB" >&2
  exit 1
fi

resolve_app_version() {
  if [[ -n "${APP_VERSION:-}" ]]; then
    printf '%s\n' "$APP_VERSION"
    return
  fi
  if [[ "${GITHUB_REF_TYPE:-}" == "tag" && -n "${GITHUB_REF_NAME:-}" ]]; then
    printf '%s\n' "$GITHUB_REF_NAME"
    return
  fi
  if [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
    printf '%s\n' "${GITHUB_REF#refs/tags/}"
    return
  fi
  local exact=""
  if exact="$(git -C "$ROOT" describe --tags --exact-match 2>/dev/null)"; then
    printf '%s\n' "$exact"
    return
  fi
  local pub=""
  pub="$(sed -n 's/^version:[[:space:]]*//p' "$ROOT/frontend/pubspec.yaml" | head -1 | tr -d '[:space:]')"
  pub="${pub%%+*}"
  if [[ -n "$pub" && "$pub" != "1.0.0" ]]; then
    printf '%s\n' "$pub"
    return
  fi
  printf '%s\n' "dev"
}

APP_VERSION="$(resolve_app_version)"
echo "==> App version $APP_VERSION"

echo "==> Building Go backend"
mkdir -p "$ROOT/backend/bin"
(cd "$ROOT/backend" && go test ./... && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X i2pd-desktop/backend/internal/version.Version=${APP_VERSION}" -o bin/i2pd-desktop-backend ./cmd/i2pd-desktop-backend)

echo "==> Building Flutter Linux release"
(cd "$ROOT/frontend" && flutter pub get && flutter analyze && flutter test && flutter build linux --release)

echo "==> Assembling AppDir"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib" "$APPDIR/usr/lib/i2pd-desktop" "$APPDIR/usr/share/i2pd" "$APPDIR/usr/share/i2pd-desktop/geoip" "$APPDIR/usr/share/applications" "$APPDIR/usr/share/icons/hicolor/256x256/apps"

python3 "$ROOT/scripts/generate_icon.py"
install -m 755 "$ROOT/packaging/AppRun" "$APPDIR/AppRun"
install -m 644 "$ROOT/packaging/i2pd-desktop.desktop" "$APPDIR/i2pd-desktop.desktop"
install -m 644 "$ROOT/packaging/i2pd-desktop.desktop" "$APPDIR/usr/share/applications/i2pd-desktop.desktop"
install -m 644 "$ROOT/packaging/i2pd-desktop.png" "$APPDIR/i2pd-desktop.png"
install -m 644 "$ROOT/packaging/i2pd-desktop.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/i2pd-desktop.png"
install -m 755 "$ROOT/backend/bin/i2pd-desktop-backend" "$APPDIR/usr/bin/i2pd-desktop-backend"
install -m 755 "$ROOT/third_party/i2pd/i2pd" "$APPDIR/usr/bin/i2pd"
install -m 644 "$ROOT/third_party/geoip/dbip-country-lite.mmdb" "$APPDIR/usr/share/i2pd-desktop/geoip/dbip-country-lite.mmdb"
install -m 644 "$ROOT/third_party/geoip/NOTICE" "$APPDIR/usr/share/i2pd-desktop/geoip/NOTICE"
if [[ -d "$ROOT/third_party/i2pd/certificates" ]]; then
  cp -a "$ROOT/third_party/i2pd/certificates" "$APPDIR/usr/share/i2pd/certificates"
fi

FLUTTER_BUNDLE="$ROOT/frontend/build/linux/x64/release/bundle"
cp -a "$FLUTTER_BUNDLE/." "$APPDIR/usr/lib/i2pd-desktop/"

echo "==> Bundling non-system shared libraries for i2pd"
bundle_libs() {
  local bin="$1"
  ldd "$bin" | awk '/=>/ {print $3}' | while read -r lib; do
    [[ -f "$lib" ]] || continue
    base="$(basename "$lib")"
    case "$base" in
      libc.so.*|libm.so.*|libpthread.so.*|libdl.so.*|librt.so.*|ld-linux*.so.*|libresolv.so.*|libanl.so.*|libutil.so.*)
        continue ;;
      libGL.so.*|libGLX.so.*|libGLdispatch.so.*|libX11.so.*|libX11-xcb.so.*|libxcb.so.*|libwayland-*.so.*)
        continue ;;
    esac
    if [[ ! -e "$APPDIR/usr/lib/$base" ]]; then
      cp -L "$lib" "$APPDIR/usr/lib/$base"
    fi
  done
}
bundle_libs "$APPDIR/usr/bin/i2pd"
# Recurse one level for bundled libs' own non-system deps.
for lib in "$APPDIR/usr/lib/"*.so*; do
  [[ -e "$lib" ]] || continue
  bundle_libs "$lib"
done

# Flutter engine libraries stay next to the Flutter binary. AppRun adds that
# directory to LD_LIBRARY_PATH so the AppImage does not ship a second copy.

echo "==> Fetching AppImage tools if needed"
APPIMAGETOOL_VERSION="1.9.1"
APPIMAGETOOL_SHA256="ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0"
APPIMAGETOOL_URL="https://github.com/AppImage/appimagetool/releases/download/${APPIMAGETOOL_VERSION}/appimagetool-x86_64.AppImage"
APPIMAGETOOL_MARKER="$TOOLS/appimagetool.sha256"
cached_digest=""
if [[ -f "$APPIMAGETOOL_MARKER" ]]; then
  cached_digest="$(tr -d '[:space:]' < "$APPIMAGETOOL_MARKER")"
fi
if [[ ! -x "$TOOLS/appimagetool/AppRun" || "$cached_digest" != "$APPIMAGETOOL_SHA256" ]]; then
  mkdir -p "$TOOLS"
  rm -rf "$TOOLS/appimagetool" "$TOOLS/appimagetool-x86_64.AppImage" "$APPIMAGETOOL_MARKER"
  curl -fL --retry 4 -o "$TOOLS/appimagetool-x86_64.AppImage" "$APPIMAGETOOL_URL"
  echo "${APPIMAGETOOL_SHA256}  $TOOLS/appimagetool-x86_64.AppImage" | sha256sum -c -
  chmod +x "$TOOLS/appimagetool-x86_64.AppImage"
  (cd "$TOOLS" && ./appimagetool-x86_64.AppImage --appimage-extract >/dev/null && rm -rf appimagetool && mv squashfs-root appimagetool)
  printf '%s\n' "$APPIMAGETOOL_SHA256" > "$APPIMAGETOOL_MARKER"
fi

echo "==> Creating AppImage"
OUT="$DIST/I2PD-Desktop-x86_64.AppImage"
ZSYNC="$OUT.zsync"
# Stable GitHub asset names: Gear Lever, AppImageUpdate, and appimageupdatetool
# resolve this string against the latest release. Keep the filename unversioned.
UPDATE_INFORMATION="gh-releases-zsync|didnt1able|why2p|latest|I2PD-Desktop-x86_64.AppImage.zsync"
rm -f "$OUT" "$ZSYNC" "$ROOT/I2PD-Desktop-x86_64.AppImage.zsync"
# appimagetool looks up zsyncmake on PATH when -u is set, and writes the
# .zsync into the current working directory rather than next to DESTINATION.
export PATH="$TOOLS/appimagetool/usr/bin:$PATH"
(
  cd "$DIST"
  ARCH=x86_64 "$TOOLS/appimagetool/AppRun" -u "$UPDATE_INFORMATION" "$APPDIR" "$OUT"
)
chmod +x "$OUT"
rm -f "$ROOT/I2PD-Desktop-x86_64.AppImage.zsync"

find_zsyncmake() {
  if command -v zsyncmake >/dev/null 2>&1; then
    command -v zsyncmake
    return
  fi
  if [[ -x "$TOOLS/appimagetool/usr/bin/zsyncmake" ]]; then
    printf '%s\n' "$TOOLS/appimagetool/usr/bin/zsyncmake"
    return
  fi
  echo "zsyncmake is required to publish AppImage delta updates" >&2
  exit 1
}

echo "==> Generating zsync from the final AppImage"
ZSYNCMAKE="$(find_zsyncmake)"
# Relative URL so AppImageUpdate fetches the AppImage next to the .zsync on the
# same GitHub Release. Regenerating after chmod keeps the checksums aligned
# with the uploaded bytes.
(
  cd "$DIST"
  "$ZSYNCMAKE" -u "I2PD-Desktop-x86_64.AppImage" -o "I2PD-Desktop-x86_64.AppImage.zsync" "I2PD-Desktop-x86_64.AppImage"
)
if [[ ! -s "$ZSYNC" ]]; then
  echo "zsync file was not written: $ZSYNC" >&2
  exit 1
fi

echo "==> Verifying embedded update information"
"$ROOT/scripts/verify_appimage_updateinfo.sh" "$OUT"

echo "Wrote $OUT"
ls -l "$OUT" "$ZSYNC"
