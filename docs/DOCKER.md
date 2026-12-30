# Docker — UMBA Workflow

**Image:** `ivonexauceumba/umba-workflow` (not yet published to Docker Hub)
**Base:** `ghcr.io/activepieces/activepieces:0.95.0`
**Architectures:** AMD64 (x86_64) and ARM64 (aarch64). Local runtime validation is ARM64 only; CI dry-run builds and scans AMD64 and builds the multi-arch OCI archive. AMD64 runtime E2E is still pending.
**Status:** Phase 2 image built and scanned locally (0 fixable HIGH/CRITICAL); not published

## Image architecture

The Dockerfile is a multi-stage build:

1. **web-build** — Node.js 24 + Bun 1.5.0 build stage, pinned to
   `$BUILDPLATFORM` because the bundle is static and architecture-independent
   (avoids running Bun/Angular under QEMU for ARM64 builds). Fetches the
   Enterprise embed SDK from upstream tag 0.95.0 (not committed), installs
   workspace dependencies, and builds the UMBA-branded web bundle.
2. **runtime** — Overlays the web bundle and branded email templates onto the
   pinned upstream `activepieces:0.95.0` image. Runs as the non-root `node`
   user. Applies OS security updates and runs
   `scripts/patch-runtime-dependencies.sh`, which upgrades the global npm CLI,
   patches vulnerable transitive `tar` call sites/overlays, fixes
   `esbuild`, updates vulnerable `.bun` transitive packages where safe,
   verifies the runtime dependency tree, and fails the build if verification
   fails. Inherits the upstream worker-aware health check; the app is probed
   on `/api/v1/health` and worker mode exits successfully.

### Phase 2 vulnerability remediation

- **Baseline (pre-Phase 2):** Trivy 0.70.0 `--severity HIGH,CRITICAL
  --ignore-unfixed` reported **224** fixable findings (7 CRITICAL, 217 HIGH)
  in the pinned upstream runtime image and bundled dependencies.
- **Remediation:** OS `apt-get upgrade`; global `npm@12.2.3` plus an overlay
  `tar@8.2.3`; removal of the stray global `esbuild` and fixed `esbuild@0.28.2`;
  replacement of vulnerable `.bun` `tar` entries with `tar@8.2.3`; patched
  `node-gyp` `tar` call sites; repointed `.bun` `esbuild@0.25.0` symlinks to the
  existing clean `0.28.1` copies. The patch script re-verifies the tree at
  build time.
- **Final local scan (fresh DB, ARM64):** **0** fixable HIGH/CRITICAL
  findings, blocking gate exit code 0. The CI dry-run AMD64 blocking Trivy
  gate also passed with 0 findings. Unfixed and lower-severity findings are
  outside the gate; rescan on every rebuild/upstream update.
- **Limitation:** the remediation is an image overlay/build patch of pinned
  upstream artifacts, not an upstream dependency upgrade. Re-validate on any
  base image bump.

## Compose hardening

All repository Compose files apply read-only root filesystems, bounded `/tmp`
tmpfs, `cap_drop: [ALL]` (minimal add-backs for Postgres/Redis),
`no-new-privileges`, an internal backend network, and `deploy.resources.limits`.
See [`SECURITY.md`](SECURITY.md) and
[`reports/PHASE_2_RUNTIME_TESTS.md`](../reports/PHASE_2_RUNTIME_TESTS.md).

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
| `umba-workflow:local` | Locally built image | Built and tested locally (ARM64) |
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

The app container binds to `127.0.0.1:${AP_PORT:-8080}:80` (default 8080).
PostgreSQL and Redis have no host ports. Workers receive
`AP_FRONTEND_URL=http://app:80` internally while `.env` keeps the external URL.

## Non-root execution

The container runs as the `node` user (uid 1000). The cache directory
(`/usr/src/app/cache`) is created and chowned to `node` in the Dockerfile.

## Health check

The app serves `/api/v1/health` on container port 80; the Compose health check
probes it internally and `curl -fsS http://127.0.0.1:${AP_PORT:-8080}/api/v1/health`
checks it from the host. The upstream base image's worker-aware HEALTHCHECK
is preserved: for `AP_CONTAINER_TYPE=WORKER` it exits 0 instead of probing the
app HTTP endpoint.

## Multi-arch

The Dockerfile and base image have AMD64 and ARM64 manifests, and Docker
BuildKit builds the host architecture automatically. The web-build stage is
pinned to `$BUILDPLATFORM`; only the runtime stage is target-specific. During
Phase 2, runtime tests ran on ARM64; the CI dry-run built and scanned the
AMD64 image and built the multi-arch OCI archive with verified SBOM,
provenance, and checksums. A local AMD64 Buildx build and emulated Node x64
smoke test also succeeded, but full-stack AMD64 runtime E2E has not been
executed locally (8 GB ARM64 host with tight memory/disk); validate AMD64
runtime on an AMD64 host/staging before public release.

## Security limitations

Containers run hardened per Compose (non-root `node` for app/worker, no Docker
socket, read-only rootfs, dropped capabilities, `no-new-privileges`, internal
backend network, resource limits), but workflow execution is `UNSANDBOXED` and
the image still carries unfixed/lower-severity advisories outside the blocking
`HIGH`/`CRITICAL` gate. Use only for a trusted single organization; see
[`SECURITY.md`](SECURITY.md). Public release remains blocked pending workflow
sandboxing, AMD64 runtime validation, and a new independent pre-release audit.

## What is NOT in the image

- PostgreSQL (separate `pgvector/pgvector:0.8.0-pg16` container)
- Redis (separate `redis:7.4-alpine` container)
- Caddy (reverse proxy, runs on the host or as a separate service)
- Credentials (loaded from `.env` at runtime)
