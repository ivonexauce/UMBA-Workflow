# Student Installation — UMBA Workflow

**Edition:** Student (local testing)  
**Compose file:** `docker-compose.student.yml`  
**Status:** Tested locally (macOS ARM64, isolated Student stack; AMD64 runtime not yet validated)

## Overview

Guided local installation for students and evaluation. All services run
locally in Docker containers bound to `127.0.0.1` only. Database and Redis
are not exposed to the public internet. Isolated testing environment — not
for production use.

## Requirements

- Docker Desktop (Mac/Windows) or Docker Engine with Docker Compose v2 (Linux)
- Git
- ~4 GB free memory for containers

## Step 1 — Clone the repository

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
```

## Step 2 — Create environment configuration

```bash
cp .env.example .env
chmod 600 .env
```

Open `.env` and set the required secrets:

```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

For student testing, keep `AP_FRONTEND_URL=http://localhost:8080` and
`AP_PORT=8080` as-is. If you change `AP_PORT`, also set
`AP_FRONTEND_URL=http://localhost:<AP_PORT>` and open that port in the browser
(the worker still reaches the app internally at `http://app:80`).

## Step 3 — Start the application

```bash
docker compose -f docker-compose.student.yml up -d --build
```

Wait for all four containers (app, worker, postgres, redis) to become healthy,
then open:

```
http://localhost:8080
```

The first account you create becomes the workspace owner.

## Step 4 — Stop and remove safely

```bash
# Stop (keeps your data in named volumes)
docker compose -f docker-compose.student.yml down

# Stop and delete Student data volumes only
docker compose -f docker-compose.student.yml down -v
```

Student volumes are isolated as `umba_workflow_student_postgres_data`,
`umba_workflow_student_redis_data`, and `umba_workflow_student_cache`.
`down -v` on the Student Compose file does not delete the main/base stack
volumes (`umba_workflow_*`).

## Reset local test data

```bash
docker compose -f docker-compose.student.yml down -v
docker compose -f docker-compose.student.yml up -d --build
```

## Services included

| Service | Role | Host exposure |
|---------|------|---------------|
| app | UMBA Workflow API + UI | `127.0.0.1:${AP_PORT:-8080}` only (default 8080) |
| worker | Flow execution worker | Internal only |
| postgres | Database (pgvector) | Internal only |
| redis | Cache + queue | Internal only |

## Not included

- HTTPS (no Caddy in student edition)
- Public access (localhost only)
- Production credentials (use `.env.example` placeholders)

## Next steps

Student backups can target the isolated stack with
`./scripts/backup.sh -f docker-compose.student.yml` (see
[`BACKUP_AND_RESTORE.md`](BACKUP_AND_RESTORE.md)).

When ready for production, see
[`PRODUCTION_DEPLOYMENT.md`](PRODUCTION_DEPLOYMENT.md) for VPS
deployment with HTTPS, persistent volumes, backups, and access control.
Production images are not yet published to Docker Hub (the Phase 2 release
dry-run passed without publishing); see
[`DOCKER_HUB_RELEASE.md`](DOCKER_HUB_RELEASE.md).
