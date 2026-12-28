# Security Review — UMBA Workflow

**Branch:** `feature/umba-workflow-rebrand`  
**Product:** UMBA Workflow (self-hosted, Activepieces CE v0.95.0 base)  
**Status:** Documented limitations — not a public multi-tenant service

## 1. Execution mode — CRITICAL

`AP_EXECUTION_MODE=UNSANDBOXED` is the default and only supported mode for
this version. Workflow code execution is **not sandboxed**. Code steps run
inside the worker process with access to:

- the worker's environment, including `AP_POSTGRES_PASSWORD`,
  `AP_ENCRYPTION_KEY`, `AP_JWT_SECRET` and the internal service hostnames;
- the Compose network, including PostgreSQL and Redis;
- the shared `umba_workflow_cache` volume mounted at `/usr/src/app/cache`.

The container runs as non-root `node` (uid 1000) and has no Docker socket
mount, but that does not isolate workflow code from the worker's credentials
or the other workflows in the same deployment.

**Use only with a trusted single organization.** Do not run untrusted
workflows and **do not** expose UMBA Workflow as a public multi-tenant service
until workflow execution isolation has been implemented and verified.

## 2. Authentication and authorization

| Control | Status | Details |
|---------|--------|---------|
| Default admin credentials | None | First account created becomes workspace owner |
| First-owner bootstrap | Documented | Create owner account immediately after deploy |
| Registration restrictions | Post-bootstrap only | No flag to disable before first account exists; set invite-only/disable after bootstrap |
| Sign-up password length | 8–64 characters | Enforced by the API |
| Session management | JWT | `AP_JWT_SECRET` signs session tokens; user tokens expire after 7 days and are checked against the user/tokenVersion |
| Logout | Client-side | The web client clears its stored token; no server-side logout endpoint was found |

Community Edition auto-verifies new sign-ups when SMTP is not configured.
Before SMTP/registration controls are configured, anyone who can reach the
instance can create an account. Complete the first owner sign-up before
exposing the instance and then enable invite-only/disable public registration.

## 3. Secrets handling

| Control | Status | Details |
|---------|--------|---------|
| `.env` in source control | No | Gitignored; `.env.example` has placeholders only; restrict local file permissions with `chmod 600 .env` |
| Secrets reused between installs | No | Generate unique per installation |
| Secrets in logs | None known | No intentional secret logging; pre-release audit verified no `.env` secret values appeared in container logs; avoid verbose HTTP body logging for webhooks/connections |
| Encryption key | Required | `AP_ENCRYPTION_KEY` (32 hex chars); encrypts stored connection credentials |
| JWT secret | Required | `AP_JWT_SECRET`; signs user, worker and engine tokens |
| Database password | Required | `AP_POSTGRES_PASSWORD` |
| API key | Optional | `AP_API_KEY` (not required for CE) |

**Generate unique secrets per installation:**
```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

Backups and volume archives contain the database, encrypted stored
credentials and configuration state. Keep them mode `0600` (the backup
script sets `umask 077`), restrict the backup directory, and encrypt copies
sent off-server.

## 4. Network exposure

| Service | Host port | Public exposure |
|---------|-----------|-----------------|
| App | `127.0.0.1:${AP_PORT:-8080}:80` | Localhost only (not public directly; `AP_PORT` default `8080`) |
| PostgreSQL | None | Internal Compose network only |
| Redis | None | Internal Compose network only |
| Worker | None | Internal Compose network only |

The worker uses `AP_FRONTEND_URL=http://app:80` internally to reach the API and
Socket.IO over the Compose network; `AP_FRONTEND_URL` in `.env` remains the
external browser/webhook URL for the app.

**Do not** expose PostgreSQL (5432) or Redis (6379) to the host or public
internet. The app should be reached only through a reverse proxy (Caddy)
that terminates HTTPS.

## 5. Reverse proxy and HTTPS

Use Caddy (or nginx/Traefik) as a reverse proxy on the host:

```caddy
workflow.umbaconsulting.com {
    encode gzip zstd
    reverse_proxy 127.0.0.1:8080
}
```

- Caddy terminates TLS and proxies to `127.0.0.1:${AP_PORT:-8080}`
- TLS is not terminated inside the app container
- `AP_FRONTEND_URL` must match the public URL exactly
- If `AP_PORT` is changed, update the Caddy upstream and `AP_FRONTEND_URL`
  to match

## 6. Telemetry and outbound network

Product telemetry is disabled by default:
- `AP_POSTHOG_PROJECT_TOKEN=` (blank) — disables browser PostHog SDK
- `AP_TELEMETRY_ENABLED=false` — disables server-side product telemetry fallback

To opt in, supply your own PostHog project token and enable product
telemetry in the platform admin settings.

Disabling product telemetry does **not** make the deployment offline. The
upstream runtime still synchronizes the piece catalog with Activepieces cloud
services (`Fetched pieces from DB and Cloud`) and serves some icons/assets
from `cdn.activepieces.com`; `/api/v1/flags` also still contains upstream
Activepieces theme/CDN defaults. Restrict egress at the host/firewall if a
deployment must avoid upstream network requests.

## 7. Unresolved limitations

| Limitation | Impact | Mitigation |
|------------|--------|------------|
| Unsandboxed execution | Workflows can run arbitrary code with worker secrets, internal network and cache volume access | Trusted single organization only; do not expose publicly; container is non-root `node` with no Docker socket |
| No pre-first-account registration lock | First signer becomes owner | Create owner account immediately after deploy, then restrict registration |
| Non-root container, shared kernel | App/worker run as `node` (uid 1000), and PostgreSQL/Redis processes run as uid 999; containers are not privileged, add no capabilities and mount no Docker socket. Host/kernel compromise and access from unsandboxed workflow code are still possible; no user-namespace remapping or seccomp customization added | Keep host patched, run only trusted images/workflows |
| Image/dependency vulnerabilities | Upstream base image and bundled dependencies include fixable HIGH/CRITICAL advisories in local scans | Do not publish publicly until upstream/base dependencies are updated and the blocking Trivy gate passes; private pilot risk must be accepted explicitly |
| No release pipeline run yet | Publication gates (CI build/test/scan, provenance/SBOM) are prepared but unexecuted | Run the workflow in dry-run first; never publish without review |
| Upstream CDN piece icons | `cdn.activepieces.com` connections | Functional exception; piece icons load from upstream |
| Upstream OAuth cloud | `secrets.activepieces.com` connections | Functional exception; OAuth flows |
| Upstream piece catalog sync | Outbound cloud catalog requests despite product telemetry off | Restrict egress if required; product telemetry itself stays off |

## 8. Safe deployment checklist

- [ ] Generate unique secrets per installation (`openssl rand -hex ...`)
- [ ] Never commit `.env`; keep it gitignored and run `chmod 600 .env`
- [ ] Set `AP_FRONTEND_URL` to the exact public URL
- [ ] Keep `AP_POSTHOG_PROJECT_TOKEN` blank unless opting in to telemetry
- [ ] Restrict egress if upstream piece catalog/CDN requests are not allowed
- [ ] Run Caddy/HTTPS reverse proxy in production
- [ ] Do not expose PostgreSQL or Redis ports
- [ ] Create the first owner account before public exposure
- [ ] Set registration to "invite only" after owner creation
- [ ] Run `./scripts/backup.sh` on a schedule, keep archives private, and copy encrypted archives off-server
- [ ] Test restores into an isolated instance before overwriting any database
- [ ] Treat this build as private-pilot/trusted-single-org only; do not publish public images until vulnerability findings are addressed and the release scan is green
