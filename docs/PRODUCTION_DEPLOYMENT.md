# Production Deployment — UMBA Workflow

**Edition:** Business (VPS self-hosting)  
**Compose file:** `docker-compose.production.yml`  
**Domain:** `workflow.umbaconsulting.com` (or your own domain)  
**Status:** Documented; not deployed

## Overview

Deploy UMBA Workflow on your own Linux VPS with HTTPS, persistent storage,
backups, and access control. You own your data and your infrastructure.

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

```bash
docker compose -f docker-compose.production.yml up -d
```

The app container is published on `127.0.0.1:8080:80` (localhost only).
PostgreSQL and Redis have no host ports.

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

# App health endpoint (localhost only)
curl -fsS http://127.0.0.1:8080/api/v1/health

# Confirm no public DB/Redis ports
ss -ltnp | grep -E ':5432|:6379'   # should return nothing
```

## Backups

```bash
./scripts/backup.sh
```

Archives are written to `backups/`. Copy them off the server.

## Upgrades

```bash
git pull
docker compose -f docker-compose.production.yml up -d
```

## Rollback

```bash
git checkout <previous-commit>
docker compose -f docker-compose.production.yml up -d
```

## Security

See [`docs/SECURITY.md`](SECURITY.md) for the full security review,
including `AP_EXECUTION_MODE=UNSANDBOXED` limitations.
