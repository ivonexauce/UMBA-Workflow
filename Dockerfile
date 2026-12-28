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

FROM node:24-bookworm-slim AS web-build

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

# Replace the upstream web bundle with the UMBA Workflow build and install the
# branded email templates used by the SMTP sender.
RUN rm -rf /usr/src/app/dist/packages/web
COPY --from=web-build /src/dist/packages/web /usr/src/app/dist/packages/web
COPY deploy/emails/ /usr/src/app/packages/server/api/src/assets/emails/

# Create the cache directory and chown it to the non-root `node` user so the
# app and worker can write to it when the container runs as `node`.
RUN mkdir -p /usr/src/app/cache && chown -R node:node /usr/src/app/cache

# Health check: the app serves /api/v1/health on port 80.
HEALTHCHECK --interval=15s --timeout=5s --retries=10 --start-period=90s \
  CMD curl -fsS http://localhost:80/api/v1/health || exit 1

# Run as the non-root `node` user (uid 1000). The upstream image provides
# this user. tini (the upstream entrypoint) handles signal forwarding and
# graceful shutdown; docker-entrypoint.sh handles AP_CONTAINER_TYPE.
USER node

# The upstream image entrypoint is `tini -- ./docker-entrypoint.sh`, which
# selects APP or WORKER mode based on AP_CONTAINER_TYPE. No CMD override is
# needed; the entrypoint starts the appropriate process.
