# Docker — UMBA Workflow

**Image:** `ivonexauceumba/umba-workflow` (not yet published to Docker Hub)  
**Base:** `ghcr.io/activepieces/activepieces:0.95.0`  
**Architectures:** AMD64 (x86_64), ARM64 (aarch64)  
**Status:** Built locally; not published

## Image architecture

The Dockerfile is a multi-stage build:

1. **web-build** — Node.js 24 + Bun 1.5.0 build stage. Fetches the Enterprise
   embed SDK from upstream tag 0.95.0 (not committed), installs workspace
   dependencies, and builds the UMBA-branded web bundle.
2. **runtime** — Overlays the web bundle and branded email templates onto the
   pinned upstream `activepieces:0.95.0` image. Runs as the non-root `node`
   user. Includes a health check on `/api/v1/health`.

The upstream image entrypoint (`tini -- ./docker-entrypoint.sh`) is preserved.
It selects APP or WORKER mode based on `AP_CONTAINER_TYPE` and handles
graceful shutdown via signal trapping.

## Build the image locally

```bash
# From the repository root
docker compose up -d --build
```

Or build just the application image:

```bash
docker build -t umba-workflow:local .
```

## Image versions

| Tag | Meaning | Status |
|-----|---------|--------|
| `umba-workflow:local` | Locally built image | Built and tested locally |
| `ivonexauceumba/umba-workflow:0.1.0` | First stable release | Not published |
| `ivonexauceumba/umba-workflow:latest` | Latest stable | Not published |
| `ivonexauceumba/umba-workflow:student` | Student edition | Not published |
| `ivonexauceumba/umba-workflow:beta` | Pre-release | Not published |

No images have been published to Docker Hub. Use `docker compose up -d --build`
to build and run from source.

## Runtime configuration

The app and worker share the same image. The mode is selected by
`AP_CONTAINER_TYPE`:

- `APP` — API server + web UI + landing page (port 80)
- `WORKER` — Flow execution worker

The app container binds to `127.0.0.1:${AP_PORT}:80`. PostgreSQL and Redis
have no host ports.

## Non-root execution

The container runs as the `node` user (uid 1000). The cache directory
(`/usr/src/app/cache`) is created and chowned to `node` in the Dockerfile.

## Health check

```bash
curl -fsS http://localhost:80/api/v1/health
```

## Multi-arch

Docker BuildKit builds the correct architecture variant for the host. No
separate image selection is required.

## What is NOT in the image

- PostgreSQL (separate `pgvector/pgvector:0.8.0-pg16` container)
- Redis (separate `redis:7.4-alpine` container)
- Caddy (reverse proxy, runs on the host or as a separate service)
- Credentials (loaded from `.env` at runtime)
