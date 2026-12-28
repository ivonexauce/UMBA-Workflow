# Security Review — UMBA Workflow

**Branch:** `feature/umba-workflow-rebrand`  
**Product:** UMBA Workflow (self-hosted, Activepieces CE v0.95.0 base)  
**Status:** Documented limitations — not a public multi-tenant service

## 1. Execution mode — CRITICAL

`AP_EXECUTION_MODE=UNSANDBOXED` is the default and only supported mode for
this version. Workflow code execution is **not sandboxed**. Untrusted
workflows can execute arbitrary code on the host.

**Do not** expose UMBA Workflow as a public multi-tenant service until
workflow execution isolation has been implemented and verified.

## 2. Authentication and authorization

| Control | Status | Details |
|---------|--------|---------|
| Default admin credentials | None | First account created becomes workspace owner |
| First-owner bootstrap | Documented | Create owner account immediately after deploy |
| Registration restrictions | Post-bootstrap only | No flag to disable before first account exists |
| Invite-only mode | Supported | Platform settings → General → Registration |
| Session management | JWT | `AP_JWT_SECRET` signs session tokens |

## 3. Secrets handling

| Control | Status | Details |
|---------|--------|---------|
| `.env` in source control | No | Gitignored; `.env.example` has placeholders only |
| Secrets reused between installs | No | Generate unique per installation |
| Secrets in logs | None known | No intentional secret logging |
| Encryption key | Required | `AP_ENCRYPTION_KEY` (32 hex chars) |
| JWT secret | Required | `AP_JWT_SECRET` |
| Database password | Required | `AP_POSTGRES_PASSWORD` |
| API key | Optional | `AP_API_KEY` (not required for CE) |

**Generate unique secrets per installation:**
```bash
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
openssl rand -hex 24   # AP_POSTGRES_PASSWORD
```

## 4. Network exposure

| Service | Host port | Public exposure |
|---------|-----------|-----------------|
| App | `127.0.0.1:8080:80` | Localhost only (not public directly) |
| PostgreSQL | None | Internal Compose network only |
| Redis | None | Internal Compose network only |
| Worker | None | Internal Compose network only |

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

- Caddy terminates TLS and proxies to `127.0.0.1:8080`
- TLS is not terminated inside the app container
- `AP_FRONTEND_URL` must match the public URL exactly

## 6. Telemetry

Telemetry is disabled by default:
- `AP_POSTHOG_PROJECT_TOKEN=` (blank) — disables browser PostHog SDK
- `AP_TELEMETRY_ENABLED=false` — disables server-side fallback

To opt in, supply your own PostHog project token and enable product
telemetry in the platform admin settings.

## 7. Unresolved limitations

| Limitation | Impact | Mitigation |
|------------|--------|------------|
| Unsandboxed execution | Workflows can run arbitrary code | Do not expose publicly; only trusted users |
| No pre-first-account registration lock | First signer becomes owner | Create owner account immediately after deploy |
| Container runs as root | Container escape risk | `USER node` added in Dockerfile; cache dir chowned |
| No image vulnerability scanning | Unknown image vulnerabilities | Pipeline prepared but not yet executed |
| Upstream CDN piece icons | `cdn.activepieces.com` connections | Functional exception; piece icons load from upstream |
| Upstream OAuth cloud | `secrets.activepieces.com` connections | Functional exception; OAuth flows |

## 8. Safe deployment checklist

- [ ] Generate unique secrets per installation (`openssl rand -hex ...`)
- [ ] Never commit `.env`; keep it gitignored
- [ ] Set `AP_FRONTEND_URL` to the exact public URL
- [ ] Keep `AP_POSTHOG_PROJECT_TOKEN` blank unless opting in to telemetry
- [ ] Run Caddy/HTTPS reverse proxy in production
- [ ] Do not expose PostgreSQL or Redis ports
- [ ] Create the first owner account before public exposure
- [ ] Set registration to "invite only" after owner creation
- [ ] Run `./scripts/backup.sh` on a schedule and copy archives off-server
