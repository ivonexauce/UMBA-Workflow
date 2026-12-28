# Local Testing — UMBA Workflow

**Machine:** MacBook Air M2, Apple Silicon ARM64, 8 GB unified memory  
**Status:** Tested locally on ARM64; AMD64 runtime NOT RUN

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
- [x] Backup and SQL restore tested in the isolated Student stack; full-volume restore and `--no-stop` were not executed
- [x] Documentation matches implementation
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
  workflow's dry-run/scan gates (not executed in CI yet)
- Docker images are built and tested locally on ARM64; AMD64 runtime is not
  validated locally, and no images are published to Docker Hub
- Workflow execution is unsandboxed and local Trivy scans report fixable
  HIGH/CRITICAL image advisories; private/trusted pilot only
