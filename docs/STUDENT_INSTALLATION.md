# Student Installation — UMBA Workflow

**Edition:** Student (local testing)  
**Compose file:** `docker-compose.student.yml`  
**Status:** Tested locally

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
```

Open `.env` and set the required secrets:

```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

For student testing, keep `AP_FRONTEND_URL=http://localhost:8080` and
`AP_PORT=8080` as-is.

## Step 3 — Start the application

```bash
docker compose -f docker-compose.student.yml up -d
```

Wait for all containers to become healthy, then open:

```
http://localhost:8080
```

The first account you create becomes the workspace owner.

## Step 4 — Stop and remove safely

```bash
# Stop (keeps your data in named volumes)
docker compose -f docker-compose.student.yml down

# Stop and delete all data (full reset)
docker compose -f docker-compose.student.yml down -v
```

## Reset local test data

```bash
docker compose -f docker-compose.student.yml down -v
docker compose -f docker-compose.student.yml up -d
```

## Services included

| Service | Role | Host exposure |
|---------|------|---------------|
| app | UMBA Workflow API + UI | `127.0.0.1:8080` only |
| worker | Flow execution worker | Internal only |
| postgres | Database (pgvector) | Internal only |
| redis | Cache + queue | Internal only |

## Not included

- HTTPS (no Caddy in student edition)
- Public access (localhost only)
- Production credentials (use `.env.example` placeholders)

## Next steps

When ready for production, see
[`docs/PRODUCTION_DEPLOYMENT.md`](PRODUCTION_DEPLOYMENT.md) for VPS
deployment with HTTPS, persistent volumes, backups, and access control.
