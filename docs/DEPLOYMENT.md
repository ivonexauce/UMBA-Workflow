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
- `AP_PORT=8080` (app binds to `127.0.0.1:8080` only)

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
| `AP_SMTP_*` | Outgoing email (optional) | your SMTP provider |

`AP_FRONTEND_URL` must be the exact public URL users open in the browser.
Auth callbacks (OAuth, SAML), webhook URLs, and form/public URLs are derived
from it. If you change it later, existing webhook URLs and OAuth redirect
registrations may need updating.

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
volumes, and restarts the stack. Copy the archives off the server. See
`scripts/backup.sh` for restore steps.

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
