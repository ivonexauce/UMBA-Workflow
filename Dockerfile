# Builds the UMBA Workflow web bundle and overlays it onto the pinned
# Activepieces 0.95.0 runtime image. The runtime image is used unmodified apart
# from the static web bundle and the branded email templates; see NOTICE.md.
#
# Multi-arch: AMD64 (x86_64) and ARM64 (aarch64) are supported. Docker
# BuildKit selects the correct Bun asset for the host architecture.
#
# Runtime: runs as the non-root `node` user (uid 1000) where compatible with
# the upstream image. The cache directory is created and chowned to `node`
# so the worker and app can write to it. The upstream `tini` entrypoint and
# `docker-entrypoint.sh` are preserved for correct signal handling and
# APP/WORKER mode selection via AP_CONTAINER_TYPE.

ARG AP_BASE_IMAGE=ghcr.io/activepieces/activepieces:0.95.0

# ---------------------------------------------------------------------------
# Stage 1: Web bundle build
# ---------------------------------------------------------------------------

# The web bundle is static, architecture-independent output. Build it on the
# build platform (native on CI) so multi-arch builds do not run Bun/Angular
# under QEMU emulation for arm64; only the runtime stage is target-specific.
FROM --platform=$BUILDPLATFORM node:24-bookworm-slim AS web-build

ENV DEBIAN_FRONTEND=noninteractive \
    BUN_VERSION=1.5.0

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        unzip \
    && rm -rf /var/lib/apt/lists/*

# Install Bun (single static binary) for the workspace build.
RUN set -eux; \
    ARCH="$(uname -m)"; \
    if [ "$ARCH" = "x86_64" ]; then \
      BUN_ASSET="bun-linux-x64-baseline"; \
    elif [ "$ARCH" = "aarch64" ]; then \
      BUN_ASSET="bun-linux-aarch64"; \
    else \
      echo "Unsupported architecture: $ARCH"; exit 1; \
    fi; \
    curl -fsSL --retry 5 --retry-delay 2 \
      "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/${BUN_ASSET}.zip" \
      -o /tmp/bun.zip; \
    unzip -q /tmp/bun.zip -d /tmp/bun; \
    mv "/tmp/bun/${BUN_ASSET}/bun" /usr/local/bin/bun; \
    chmod +x /usr/local/bin/bun; \
    rm -rf /tmp/bun /tmp/bun.zip; \
    bun --version

WORKDIR /src

# Fetch the non-committed embed SDK before installing workspace dependencies.
# The SDK is not committed to this repository; see NOTICE.md for license terms.
COPY scripts/fetch-embed-sdk.sh scripts/fetch-embed-sdk.sh
RUN chmod +x scripts/fetch-embed-sdk.sh && ./scripts/fetch-embed-sdk.sh

# Copy the workspace manifests first for better layer caching.
COPY package.json bun.lock bunfig.toml .npmrc tsconfig.base.json ./
COPY packages/core ./packages/core
COPY packages/pieces/framework ./packages/pieces/framework
COPY packages/web ./packages/web

RUN --mount=type=cache,target=/root/.bun/install/cache \
    bun install --frozen-lockfile

RUN cd packages/web && bun run build

# ---------------------------------------------------------------------------
# Stage 2: Production runtime
# ---------------------------------------------------------------------------

FROM ${AP_BASE_IMAGE}

WORKDIR /usr/src/app

# Phase 2 security remediation: update Debian packages in the pinned upstream
# base image and replace vulnerable global/runtime npm tooling. Versions are
# pinned and the release workflow's blocking Trivy scan verifies the result.
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*
# Remove the upstream global esbuild 0.25.0 (vulnerable Go stdlib) in its own
# layer so the base-image binary is hidden by a whiteout before the fixed
# release is installed in the next layer.
RUN rm -rf /usr/local/lib/node_modules/esbuild /usr/local/bin/esbuild
RUN npm install -g --no-fund --no-audit npm@12.2.3 esbuild@0.28.2 \
    && npm cache clean --force

# Replace vulnerable packages inside the upstream Bun isolated store with
# fixed, integrity-verified releases, copy the upstream fixed esbuild 0.28.1
# store entries into use, and patch npm's tar 7.x call sites for tar 8.2.3
# (see scripts/patch-runtime-dependencies.sh).
COPY scripts/patch-runtime-dependencies.sh /tmp/patch-runtime-dependencies.sh
RUN chmod 0755 /tmp/patch-runtime-dependencies.sh \
    && /tmp/patch-runtime-dependencies.sh \
    && rm -f /tmp/patch-runtime-dependencies.sh

# Replace the upstream web bundle with the UMBA Workflow build and install the
# branded email templates used by the SMTP sender.
RUN rm -rf /usr/src/app/dist/packages/web
COPY --from=web-build /src/dist/packages/web /usr/src/app/dist/packages/web
COPY deploy/emails/ /usr/src/app/packages/server/api/src/assets/emails/

# Create the cache directory and chown it to the non-root `node` user so the
# app and worker can write to it when the container runs as `node`.
RUN mkdir -p /usr/src/app/cache && chown -R node:node /usr/src/app/cache

# Health check: keep the upstream worker-aware HEALTHCHECK. It exits 0 for
# AP_CONTAINER_TYPE=WORKER and probes /api/v1/health on AP_PORT (Compose sets
# AP_PORT=80) for the app.

# Run as the non-root `node` user (uid 1000). The upstream image provides
# this user. tini (the upstream entrypoint) handles signal forwarding and
# graceful shutdown; docker-entrypoint.sh handles AP_CONTAINER_TYPE.
USER node

# The upstream image entrypoint is `tini -- ./docker-entrypoint.sh`, which
# selects APP or WORKER mode based on AP_CONTAINER_TYPE. No CMD override is
# needed; the entrypoint starts the appropriate process.
