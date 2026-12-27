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

## Steps

### 1. Clone and configure

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand   # or main after the base is pushed

cp .env.example .env
```

### 2. Generate secrets in `.env`

```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY (32 hex chars)
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

Edit `.env` and set:

- `AP_FRONTEND_URL=https://workflow.umbaconsulting.com`  (required — used for sign-in redirects, email links, OAuth callbacks, form/public URLs and webhook URLs)
- `AP_POSTGRES_PASSWORD=<strong password>`
- `AP_ENCRYPTION_KEY=<32 hex chars>`
- `AP_JWT_SECRET=<32 hex chars>`
- `AP_PORT=8080` (host publish port only: the app is published on
  `127.0.0.1:8080` and listens on port `80` inside the container; Compose
  overrides `AP_PORT=80` for the container processes)

Optional SMTP (only needed for email verification / password reset / invites):

- `AP_SMTP_HOST`, `AP_SMTP_PORT`, `AP_SMTP_USERNAME`, `AP_SMTP_PASSWORD`
- `AP_SMTP_SENDER_NAME=UMBA Workflow`, `AP_SMTP_SENDER_EMAIL=`

### 3. Start the stack

```bash
docker compose up -d --build
```

The app container is published on `127.0.0.1:8080:80` (localhost only, not
exposed to the public internet directly).

### 4. Put HTTPS in front

Use Caddy (or nginx/Traefik) as a reverse proxy to serve HTTPS with automatic
certificates:

```caddy
workflow.umbaconsulting.com {
    encode gzip zstd
    reverse_proxy 127.0.0.1:8080
}
```

Run Caddy on the host (outside Compose) or as a separate Compose service. The
example `deploy/Caddyfile` proxies to `127.0.0.1:8080`.

### 5. First sign-in

Open https://workflow.umbaconsulting.com. The first account you create becomes
the workspace owner.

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
volumes, and restarts the stack. Archives are written to `backups/` with a
timestamp, e.g. `umba-workflow-20261227-120000.sql.gz` plus one tar per named
volume. Copy the archives off the server and test restores periodically.

### Restore

Restore the database dump with the stack running but app/worker stopped:

```bash
# Load the values from .env
set -a; . ./.env; set +a

docker compose stop app worker
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker compose exec -T postgres psql \
      -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
docker compose start app worker
```

For a full volume restore (for example after moving to a new server), stop all
services first, then extract each archived volume into its named volume:

```bash
docker compose down
docker run --rm -v umba_workflow_postgres_data:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-postgres_data.tar.gz -C /target'
docker run --rm -v umba_workflow_redis_data:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-redis_data.tar.gz -C /target'
docker run --rm -v umba_workflow_cache:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-cache.tar.gz -C /target'
docker compose up -d
```

The database dump is enough to restore flows, connections, users, tables and
run history on the same deployment. Volume archives also cover filesystem
state for a clean server rebuild.

## Updates

```bash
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
- Upstream CDN piece icon URLs (`cdn.activepieces.com/pieces/...`) and OAuth
  cloud endpoints (`secrets.activepieces.com`) remain functional exceptions
- DNS is not changed by this repository — you manage your own domain
