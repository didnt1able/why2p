# syntax=docker/dockerfile:1
# Multi-stage image for Podman and Docker. Desktop AppImage packaging is unchanged.

ARG I2PD_VERSION=3.0.0.1
ARG GO_VERSION=1.27.5
ARG FLUTTER_VERSION=3.50.3
ARG GEOIP_MONTH=2026-12

FROM debian:bookworm-slim AS i2pd-build
ARG I2PD_VERSION
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake git ca-certificates patch \
      libboost-dev libboost-filesystem-dev libboost-program-options-dev \
      libboost-atomic-dev libssl-dev zlib1g-dev libminiupnpc-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY patches/i2pd-i2pcontrol-skip-token.patch /tmp/i2pd-i2pcontrol-skip-token.patch
RUN git clone --depth 1 --branch "${I2PD_VERSION}" https://github.com/PurpleI2P/i2pd.git i2pd \
    || git clone --depth 1 --branch 3.0.0 https://github.com/PurpleI2P/i2pd.git i2pd
RUN if ! grep -q 'auth field, not a RouterInfo key' i2pd/daemon/I2PControlHandlers.cpp; then \
      patch -p1 -d i2pd < /tmp/i2pd-i2pcontrol-skip-token.patch; \
    fi
RUN cmake -S i2pd/build -B /tmp/i2pd-build \
      -DCMAKE_BUILD_TYPE=Release -DWITH_UPNP=ON -DWITH_LIBRARY=OFF -DWITH_BINARY=ON -DWITH_TORRENTS=OFF \
    && cmake --build /tmp/i2pd-build -j"$(nproc)" \
    && install -D -m 755 /tmp/i2pd-build/i2pd /out/i2pd \
    && mkdir -p /out/certificates \
    && cp -a i2pd/contrib/certificates/. /out/certificates/

FROM debian:bookworm-slim AS go-build
ARG GO_VERSION
ARG APP_VERSION=dev
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz" | tar -C /usr/local -xz
ENV PATH="/usr/local/go/bin:${PATH}"
WORKDIR /src/backend
COPY backend/go.mod backend/go.sum ./
RUN go mod download
COPY backend/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X i2pd-desktop/backend/internal/version.Version=${APP_VERSION}" -o /out/i2pd-desktop-backend ./cmd/i2pd-desktop-backend

FROM debian:bookworm-slim AS flutter-build
ARG FLUTTER_VERSION
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git unzip xz-utils libglu1-mesa \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
      | tar -C /opt -xJ \
    && git config --global --add safe.directory /opt/flutter
ENV PATH="/opt/flutter/bin:${PATH}"
WORKDIR /src/frontend
COPY frontend/ ./
RUN flutter config --no-analytics --enable-web \
    && flutter pub get \
    && flutter build web --release

FROM debian:bookworm-slim AS geoip
ARG GEOIP_MONTH
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gzip \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /out \
    && curl -fsSL --retry 4 -o /tmp/dbip.mmdb.gz \
      "https://download.db-ip.com/free/dbip-country-lite-${GEOIP_MONTH}.mmdb.gz" \
    && gzip -dc /tmp/dbip.mmdb.gz > /out/dbip-country-lite.mmdb

FROM debian:bookworm-slim
LABEL io.containers.autoupdate="registry"
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates wget \
      libboost-filesystem1.74.0 libboost-program-options1.74.0 \
      libssl3 zlib1g libminiupnpc17 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 1000 --home /data --shell /usr/sbin/nologin why2p \
    && mkdir -p /data /downloads /usr/share/why2p/web /usr/share/i2pd/certificates \
      /usr/share/i2pd-desktop/geoip \
    && chown -R why2p:why2p /data /downloads

COPY --from=i2pd-build /out/i2pd /usr/local/bin/i2pd
COPY --from=i2pd-build /out/certificates/ /usr/share/i2pd/certificates/
COPY --from=go-build /out/i2pd-desktop-backend /usr/local/bin/i2pd-desktop-backend
COPY --from=flutter-build /src/frontend/build/web/ /usr/share/why2p/web/
COPY --from=geoip /out/dbip-country-lite.mmdb /usr/share/i2pd-desktop/geoip/dbip-country-lite.mmdb

ENV WHY2P_WEB_DIR=/usr/share/why2p/web \
    WHY2P_LISTEN=0.0.0.0:8080 \
    WHY2P_DATA_DIR=/data \
    WHY2P_DOWNLOADS_DIR=/downloads \
    WHY2P_I2PD_PORT=45678 \
    I2PD_DESKTOP_I2PD=/usr/local/bin/i2pd \
    I2PD_DESKTOP_CERTS=/usr/share/i2pd/certificates \
    I2PD_DESKTOP_GEOIP=/usr/share/i2pd-desktop/geoip/dbip-country-lite.mmdb

USER why2p
WORKDIR /data
EXPOSE 8080 4444 4447 7656 45678/tcp 45678/udp
VOLUME ["/data", "/downloads"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/v1/health | grep -q '"ok":true' || exit 1

ENTRYPOINT ["/usr/local/bin/i2pd-desktop-backend"]
CMD ["--i2pd", "/usr/local/bin/i2pd"]
