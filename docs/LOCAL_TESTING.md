# Local Testing — UMBA Workflow

**Machine:** MacBook Air M2, Apple Silicon ARM64, 8 GB unified memory  
**Status:** Tested locally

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
# 9. Test backup and restore
./scripts/backup.sh

# 10. Restart persistence
docker compose restart app worker

# 11. Shutdown
docker compose down
```

## Acceptance criteria

- [ ] Dockerfile builds without errors
- [ ] Compose configuration validates (`docker compose config`)
- [ ] All containers start and become healthy
- [ ] App health endpoint responds
- [ ] Worker processes a test workflow
- [ ] Frontend is accessible at `http://localhost:8080`
- [ ] PostgreSQL and Redis remain private (no host ports)
- [ ] Data survives container recreation
- [ ] Backup and restore tested
- [ ] Documentation matches implementation
- [ ] Working tree is clean except for intentional changes
- [ ] No secrets committed

## Resource constraints

On an 8 GB Mac, avoid running the full test suite and Docker builds
concurrently. Build the image first, then run tests separately.

## Known limitations

- Full typecheck reports pre-existing errors in trimmed upstream
  `shared`/`pieces-framework` code (not caused by UMBA changes)
- Full-tree ESLint OOMs on 8 GB Mac (scoped file linting works)
- Docker images built locally; not published to Docker Hub
