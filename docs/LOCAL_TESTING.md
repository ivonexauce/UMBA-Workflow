# Local Testing — UMBA Workflow

**Machine:** MacBook Air M2, Apple Silicon ARM64, 8 GB unified memory  
**Status:** Phase 2 verified locally on ARM64 (hardening, browser, backup/restore, restart/persistence); AMD64 runtime NOT RUN (CI builds/scans AMD64 in dry-run)

## Overview

Local testing checklist for UMBA Workflow on Apple Silicon. Resource
efficiency is important — do not compile repeatedly; use Docker BuildKit
caching.

## Prerequisites

- Docker Desktop (Apple Silicon) or Docker Engine
- ~4 GB free memory
- Git

## Test procedure

```bash
# 1. Clone and configure
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env
chmod 600 .env

# 2. Generate secrets
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD

# 3. Build and start
docker compose up -d --build

# 4. Check service health
docker compose ps

# 5. App health endpoint
curl -fsS http://127.0.0.1:8080/api/v1/health

# 6. Open the application
open http://localhost:8080

# 7. Register first account (becomes workspace owner)
# 8. Create and run a test workflow
# 9. Test backup and restore (Student stack is isolated; base uses no -f)
./scripts/backup.sh -f docker-compose.student.yml

# 10. Restart persistence
docker compose restart app worker

# 11. Shutdown
docker compose down
```

## Acceptance criteria

- [x] Dockerfile builds without errors
- [x] Compose configuration validates (`docker compose config`)
- [x] All containers start and become healthy
- [x] App health endpoint responds
- [x] Worker processes a test workflow (webhook and scheduled runs executed)
- [x] Frontend is accessible at `http://localhost:8080`
- [x] PostgreSQL and Redis remain private (no host ports)
- [x] Data survives container recreation/restart (`docker compose down` then `up -d`)
- [x] Full-volume restore, `--no-stop` backup, and restart/persistence verified in the isolated Student stack in Phase 2
- [x] Blocking Trivy scan reports 0 fixable HIGH/CRITICAL findings (local ARM64, fresh DB)
- [x] Compose hardening runtime checks (read-only rootfs, tmpfs, cap drop, no-new-privileges, internal network, resource limits) and code-step E2E in a disposable stack
- [x] Interactive browser checks on the disposable Student stack (landing, unauthenticated redirect, UI sign-in, flow listing, builder)
- [x] Release workflow dry-run passed in GitHub Actions (run 52704905087, 2026-12-30)
- [ ] AMD64 runtime E2E (CI builds/scans AMD64; AMD64 runtime validation is pending)
- [x] Documentation matches implementation (Phase 2)
- [x] Working tree is clean except for intentional changes
- [x] No secrets committed

## Resource constraints

On an 8 GB Mac, avoid running the full test suite and Docker builds
concurrently. Build the image first, then run tests separately.

## Known limitations

- Full `bun run typecheck` fails in the trimmed upstream workspace with TS2305
  missing exports from `@activepieces/shared` (pre-existing upstream migration
  drift, not caused by the UMBA rebrand files)
- Full `bun run lint` fails in ESLint 8.57 (`import/namespace` crash in
  `eslint-plugin-import`); with that rule disabled it reports hundreds of
  pre-existing errors across upstream and changed files, so full lint is not
  a release gate
- Passing release checks: Tailwind class check, 4 focused web test files
  (37 tests), production web build, Compose config validation, and the release
  workflow's dry-run/scan gates (CI run 52704905087 passed)
- Docker images are built and tested locally on ARM64; CI dry-run builds and
  scans AMD64 and verifies the multi-arch OCI archive with SBOM/provenance.
  AMD64 runtime is not validated locally, and no images are published to
  Docker Hub.
- Workflow execution is unsandboxed and the Phase 2 image passes the blocking
  Trivy `HIGH,CRITICAL` gate with 0 fixable findings (baseline 224 remediated);
  unfixed and lower-severity advisories remain outside the gate. Private/trusted
  pilot only.
- First start after an empty or older database can run a CPU/memory-intensive
  upstream piece catalog sync; the app memory limit is 2G (worker 1G) to leave
  room for Node's cgroup-based V8 heap. Allow time for the app health check to
  pass and keep ~4 GB free memory for containers.
