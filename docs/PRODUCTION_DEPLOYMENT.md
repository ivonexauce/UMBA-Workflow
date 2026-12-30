# Production Deployment — UMBA Workflow

**Edition:** Business (VPS self-hosting)  
**Compose file:** `docker-compose.production.yml`  
**Domain:** `workflow.umbaconsulting.com` (or your own domain)  
**Status:** Documented; not deployed; production image tag not yet published (Phase 2 release dry-run passed 2026-12-30)

## Overview

Deploy UMBA Workflow on your own Linux VPS with HTTPS, persistent storage,
backups, and access control. You own your data and your infrastructure.

> **Pre-release state:** `docker-compose.production.yml` defaults to
> `ivonexauceumba/umba-workflow:0.1.0`, which is **not published** to Docker
> Hub yet. Until controlled publication, evaluate from source with
> `docker build -t umba-workflow:local .` and
> `UMBA_IMAGE=umba-workflow:local docker compose -f docker-compose.production.yml up -d`.
> The production Compose file shares project/volumes with the base Compose file
> (`umba_workflow_*`) by design; do not run base and production stacks at the
> same time. Student Edition uses isolated `umba_workflow_student_*` volumes.
>
> Workflow execution is unsandboxed; this guide is for a private, trusted
> single-organization instance, not a public multi-tenant service. See
> [`SECURITY.md`](SECURITY.md).

## Prerequisites

- A Linux VPS with Docker Engine and Docker Compose v2
- A domain pointed at the VPS (e.g. `workflow.umbaconsulting.com`)
- Ports 80 and 443 open for HTTP/HTTPS
- ~4 GB of free memory for containers
- A reverse proxy with automatic HTTPS (Caddy recommended)

## Step 1 — Clone and configure

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env
chmod 600 .env
```

## Step 2 — Generate secrets

```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY (32 hex chars)
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

Edit `.env` and set:

| Variable | Purpose | Example |
|----------|---------|---------|
| `AP_FRONTEND_URL` | Sign-in redirects, OAuth, webhooks | `https://workflow.umbaconsulting.com` |
| `AP_ENCRYPTION_KEY` | Data encryption key | `openssl rand -hex 16` |
| `AP_JWT_SECRET` | JWT signing secret | `openssl rand -hex 32` |
| `AP_POSTGRES_PASSWORD` | Database password | `openssl rand -hex 24` |
| `AP_PORT` | Host publish port | `8080` |

**Never reuse secrets between installations.** Generate unique values for
every deployment. Do not commit `.env`.

Optional SMTP (for email verification / password reset / invites):

```
AP_SMTP_HOST=...
AP_SMTP_PORT=587
AP_SMTP_USERNAME=...
AP_SMTP_PASSWORD=...
AP_SMTP_SENDER_NAME=UMBA Workflow
AP_SMTP_SENDER_EMAIL=...
```

## Step 3 — Start the stack

Pre-release source-built image (until Docker Hub publication is approved):

```bash
docker build -t umba-workflow:local .
UMBA_IMAGE=umba-workflow:local docker compose -f docker-compose.production.yml up -d
```

After a controlled Docker Hub publication, use the default pinned image:

```bash
docker compose -f docker-compose.production.yml up -d
```

The app container is published on `127.0.0.1:${AP_PORT:-8080}:80` (localhost
only; default `8080`). PostgreSQL and Redis have no host ports. If you change
`AP_PORT`, update the Caddy upstream port and `AP_FRONTEND_URL` to match.

## Step 4 — Put HTTPS in front (Caddy)

Create `/etc/caddy/Caddyfile`:

```caddy
workflow.umbaconsulting.com {
    encode gzip zstd
    reverse_proxy 127.0.0.1:8080
}
```

Run Caddy on the host (outside Compose) or as a separate Compose service.
Caddy handles automatic HTTPS certificates and proxies to the app container.
`deploy/Caddyfile` targets `127.0.0.1:8080`; update it if `AP_PORT` changes.

## Step 5 — Owner setup

The first account created becomes the workspace owner:

1. Open `https://workflow.umbaconsulting.com/sign-up`
2. Create the first account (becomes workspace owner)
3. Go to Platform settings → General → Registration
4. Set registration to "invite only" or disable public sign-up
5. Invite teammates through the platform admin members page

**Do not expose the instance publicly before creating the owner account.**

## Step 6 — Verify

```bash
# Check all services are healthy
docker compose -f docker-compose.production.yml ps

# App health endpoint (localhost only; substitute AP_PORT if changed)
curl -fsS http://127.0.0.1:8080/api/v1/health

# Confirm no public DB/Redis ports
ss -ltnp | grep -E ':5432|:6379'   # should return nothing
```

## Backups

```bash
./scripts/backup.sh -f docker-compose.production.yml
```

Archives are written with mode `0600` to `backups/`; the script restarts the
stack even on failure and auto-detects the production stack's volumes. Keep
archives private and encrypt copies off-server. Test restores into an
isolated instance first — see [`BACKUP_AND_RESTORE.md`](BACKUP_AND_RESTORE.md).

## Upgrades

Take a backup first, then deploy the new pinned image tag/published release:

```bash
./scripts/backup.sh -f docker-compose.production.yml
# Update the image tag in docker-compose.production.yml (or set UMBA_IMAGE)
docker compose -f docker-compose.production.yml pull
docker compose -f docker-compose.production.yml up -d
```

For a source-built evaluation image, rebuild `umba-workflow:local` and
re-run with `UMBA_IMAGE=umba-workflow:local`.

## Rollback

Take a backup and redeploy the previous published image tag (`UMBA_IMAGE` or
the pin in Compose):

```bash
UMBA_IMAGE=ivonexauceumba/umba-workflow:<previous-tag> \
  docker compose -f docker-compose.production.yml up -d
```

Named volumes persist data across rollbacks, but database migrations may be
forward-only. If the previous version cannot run against the migrated schema,
restore the pre-update database dump. See [`BACKUP_AND_RESTORE.md`](BACKUP_AND_RESTORE.md).

## Security

See [`docs/SECURITY.md`](SECURITY.md) for the full security review,
including `AP_EXECUTION_MODE=UNSANDBOXED` limitations, outbound upstream
catalog/CDN requests, container hardening, and the Phase 2 image scan status
(0 fixable HIGH/CRITICAL findings on the local ARM64 image and CI dry-run AMD64
image). Public publication remains blocked pending workflow sandboxing, AMD64
runtime validation, a publish-path rehearsal, and a new independent
pre-release audit.
