# Deployment

Deploy UMBA Workflow (app + landing page) at `workflow.umbaconsulting.com` (or
your own domain) using the repository's supported Docker Compose setup.

> **Important:** This document describes how to deploy the software yourself.
> It does **not** change DNS, deploy to Hostinger, push secrets, or publish
> releases. You are responsible for your own domain, DNS, and hosting.

## Supported deployment method

The repository provides a multi-stage `Dockerfile` and `docker-compose.yml`.
The Dockerfile:

1. Builds the UMBA Workflow web bundle with Bun (replacing Activepieces branding)
2. Overlays it onto the pinned upstream image
   `ghcr.io/activepieces/activepieces:0.95.0`
3. Copies branded email templates (`deploy/emails/`) into the API's email
   assets path

The app, landing page, and API all run same-origin from a single container.

## Project layout

```
Dockerfile            # Multi-stage build: web bundle → upstream runtime image
.dockerignore
docker-compose.yml    # app, worker, postgres, redis services
.env.example          # Copy to .env and fill in secrets
deploy/Caddyfile      # Reverse proxy for workflow.umbaconsulting.com (HTTPS)
deploy/emails/        # Branded email templates (UMBA Workflow wordmark)
scripts/backup.sh     # Database + volume backup script
NOTICE.md             # Third-party license notices
```

## Prerequisites (VPS)

- A Linux VPS with Docker Engine and Docker Compose v2
- A domain pointed at the VPS (e.g. `workflow.umbaconsulting.com`)
- Ports 80 and 443 open for HTTP/HTTPS
- Around 4 GB of free memory for the containers
- A reverse proxy with automatic HTTPS (Caddy is used in the example)

## Private staging checklist

Before pointing DNS at the VPS, verify the stack on `127.0.0.1` only:

1. Clone and configure (steps below), but **do not** set `AP_FRONTEND_URL` to the public domain yet — keep `http://localhost:8080` for staging.
2. `docker compose up -d --build`
3. Confirm the app binds to `127.0.0.1` only:
   ```bash
   docker compose ps --format "{{.Name}} {{.Ports}}"
   # app should show: 127.0.0.1:<AP_PORT>->80/tcp (default 8080)
   # postgres, redis and worker should show NO host port mapping
   ```
4. Confirm database and Redis ports are not publicly exposed:
   ```bash
   # These should return nothing (no host ports mapped)
   ss -ltnp | grep -E ':5432|:6379'
   ```
5. Verify `https` termination happens at the reverse proxy (Caddy on the host), not inside the app container:
   ```bash
   cat deploy/Caddyfile
   # workflow.umbaconsulting.com {
   #     reverse_proxy 127.0.0.1:8080
   # }
   ```

## Steps

### 1. Clone and configure

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand   # staging branch; do not merge to main

cp .env.example .env
chmod 600 .env
```

### 2. Generate secrets in `.env`

```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY (32 hex chars)
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

Edit `.env` and set:

- `AP_FRONTEND_URL` — for staging keep `http://localhost:8080`; for production set `https://workflow.umbaconsulting.com` (used for sign-in redirects, email links, OAuth callbacks, form/public URLs and webhook URLs)
- `AP_POSTGRES_PASSWORD=<strong password>`
- `AP_ENCRYPTION_KEY=<32 hex chars>`
- `AP_JWT_SECRET=<32 hex chars>`
- `AP_PORT=8080` (host publish port only: the app is published on `127.0.0.1:${AP_PORT:-8080}` and listens on port `80` inside the container; Compose overrides `AP_PORT=80` for the container processes. If you change `AP_PORT`, update the Caddy upstream port and `AP_FRONTEND_URL` to match)

Optional SMTP (only needed for email verification / password reset / invites):

- `AP_SMTP_HOST`, `AP_SMTP_PORT`, `AP_SMTP_USERNAME`, `AP_SMTP_PASSWORD`
- `AP_SMTP_SENDER_NAME=UMBA Workflow`, `AP_SMTP_SENDER_EMAIL=`

### 3. Start the stack

```bash
docker compose up -d --build
```

The app container is published on `127.0.0.1:${AP_PORT:-8080}:80` (localhost only, not exposed to the public internet directly; default `8080`).

### 4. Put HTTPS in front

Use Caddy (or nginx/Traefik) as a reverse proxy to serve HTTPS with automatic certificates:

```caddy
workflow.umbaconsulting.com {
    encode gzip zstd
    reverse_proxy 127.0.0.1:8080
}
```

Run Caddy on the host (outside Compose) or as a separate Compose service. The example `deploy/Caddyfile` proxies to `127.0.0.1:8080`. If you change `AP_PORT`, update the Caddy upstream port, `deploy/Caddyfile`, and `AP_FRONTEND_URL`.

### 5. Owner setup — prevent public registration before you create the owner

The first account created on a fresh UMBA Workflow instance becomes the workspace owner. To prevent public registration before you (the administrator) create that owner account:

**Option A — staging-only (no SMTP yet):** Before opening the instance publicly, complete sign-up yourself at `http://localhost:8080/sign-up` (or via the landing page "Open Workflow"). This first account becomes the owner. Only then point DNS / expose HTTPS.

**Option B — block public sign-up via platform settings:** After creating the owner account, sign in as owner and go to Platform settings → General → Registration. Set registration to "invite only" or disable public sign-up so no additional accounts can self-register. Invite teammates through the platform admin members page instead.

There is no configuration flag to disable registration before the first account exists — the first account is intentionally unconstrained so you can bootstrap. Treat the first sign-up as a privileged step and perform it immediately after deploying, before exposing the instance to users.

Verify owner registration:
- Open `https://workflow.umbaconsulting.com` (or `http://localhost:8080` staging).
- The landing page "Open Workflow" CTA links to `/sign-in`; unauthenticated access to `/flows` redirects to `/sign-in`.
- Create the first account; it becomes workspace owner. Confirm via the automations dashboard.

### 6. First sign-in

Open https://workflow.umbaconsulting.com. The first account you create becomes the workspace owner.

## Required environment variables and public URLs

| Variable | Purpose | Example |
|---|---|---|
| `AP_FRONTEND_URL` | Sign-in redirects, email links, OAuth callbacks, webhook URLs, form URLs | `https://workflow.umbaconsulting.com` |
| `AP_ENCRYPTION_KEY` | Data encryption key (32 hex chars) | `openssl rand -hex 16` |
| `AP_JWT_SECRET` | JWT signing secret | `openssl rand -hex 32` |
| `AP_POSTGRES_PASSWORD` | Database password | strong password |
| `AP_TELEMETRY_ENABLED` | Server-side product telemetry fallback; keep `false` unless opted in | `false` |
| `AP_POSTHOG_PROJECT_TOKEN` | Browser analytics token; blank disables the default upstream PostHog project | (blank) |
| `AP_SMTP_*` | Outgoing email (optional) | your SMTP provider |

`AP_FRONTEND_URL` must be the exact public URL users open in the browser.
Auth callbacks (OAuth, SAML), webhook URLs, and form/public URLs are derived
from it. If you change it later, existing webhook URLs and OAuth redirect
registrations may need updating.

Product telemetry is off by default in `.env.example`: `AP_POSTHOG_PROJECT_TOKEN`
is blank so the web app does not initialise the upstream default PostHog
project, and `AP_TELEMETRY_ENABLED=false` disables the server fallback. To opt
in later, supply your own PostHog project token and enable product telemetry
in the platform admin settings.

Disabling product telemetry does not make the instance fully offline: the
upstream runtime still synchronizes the piece catalog with Activepieces cloud
and loads some CDN assets. Restrict egress at the host/firewall if needed.

## Persistent storage

Named Docker volumes:

- `umba_workflow_postgres_data` — PostgreSQL data
- `umba_workflow_redis_data` — Redis data (with AOF)
- `umba_workflow_cache` — app cache (`/usr/src/app/cache`)

Containers can be recreated without losing workflows or connections.

### Backups

```bash
./scripts/backup.sh
```

This stops the app/worker, dumps the PostgreSQL database, archives the named
volumes, and restarts the stack (an `EXIT` trap restarts stopped services if a
step fails). Archives are written with mode `0600` to `backups/` with a
timestamp, e.g. `umba-workflow-20261227-120000.sql.gz` plus one tar per named
volume. Backup archives contain credentials/data: keep them private, encrypt
copies sent off-server, and test restores periodically into an isolated
instance. See [`BACKUP_AND_RESTORE.md`](BACKUP_AND_RESTORE.md) for options
(including `-f docker-compose.student.yml` and `--no-stop`) and restore steps.

### Restore

Follow [`BACKUP_AND_RESTORE.md`](BACKUP_AND_RESTORE.md). Restore the database
dump with the stack running but app/worker stopped:

```bash
# Load the values from .env
set -a; . ./.env; set +a

docker compose stop app worker
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker compose exec -T postgres psql \
      -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
docker compose start app worker
```

For a full volume restore, stop all services and extract each archive into
its actual named volume (the backup doc shows how to verify volume names and
isolated restore testing). Never overwrite an existing production database
without testing the restore first.

The database dump is enough to restore flows, connections, users, tables and
run history on the same deployment. Volume archives also cover filesystem
state for a clean server rebuild.

**Never overwrite an existing production database.** Test restores into an
isolated instance first (different port / fresh database), e.g.:

```bash
docker run --rm --name umba-restore-test-pg -e POSTGRES_PASSWORD=restoretest \
  -p 127.0.0.1:55432:5432 -d pgvector/pgvector:0.8.0-pg16
docker exec umba-restore-test-pg psql -U postgres \
  -c "CREATE ROLE umba_workflow LOGIN;" \
  -c "CREATE DATABASE umba_restore_test;"
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker exec -i umba-restore-test-pg psql -U postgres -d umba_restore_test
```

### Rollback

To roll back a bad update, take a backup, redeploy the previous commit/image,
and assess migration reversibility:

```bash
git checkout <previous-commit>
docker compose up -d --build
```

Named volumes persist data across rollbacks. If a migration was applied, roll
back the code first and restore the pre-update database dump if needed. For
production-image deployments see [`PRODUCTION_DEPLOYMENT.md`](PRODUCTION_DEPLOYMENT.md).

## Updates

```bash
./scripts/backup.sh
git pull
docker compose up -d --build
```

Named volumes persist data across updates.

## Limitations

- Enterprise-only features (SSO, embedded portals, platform-managed SMTP) are
  not enabled in this default Community Edition setup
- The app is self-hosted software — there is no hosted UMBA Workflow service
- The upstream `THEME` flag still seeds Activepieces defaults server-side; the
  web UI normalizes them to UMBA at runtime
- Upstream CDN piece icon URLs (`cdn.activepieces.com/pieces/...`), OAuth
  cloud endpoints (`secrets.activepieces.com`), and upstream piece catalog
  synchronization remain outbound network dependencies even when product
  telemetry is disabled
- DNS is not changed by this repository — you manage your own domain
