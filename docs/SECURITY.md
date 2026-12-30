# Security Review — UMBA Workflow

**Branch:** `feature/umba-workflow-rebrand`  
**Product:** UMBA Workflow (self-hosted, Activepieces CE v0.95.0 base)  
**Status:** Private-pilot only — not a public multi-tenant service. Phase 2 (2026-12-30) remediated fixable `HIGH`/`CRITICAL` image findings, hardened Compose containers, verified the release pipeline in dry-run, and executed full-volume restore, `--no-stop` backup, restart/persistence, and browser tests on ARM64. Unsandboxed execution remains an open public-release blocker; AMD64 runtime validation and a new independent pre-release audit remain outstanding.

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
until workflow execution isolation has been implemented and verified. The
Phase 2 sandbox design and threat model are in
[`reports/WORKFLOW_SANDBOX_ARCHITECTURE.md`](../reports/WORKFLOW_SANDBOX_ARCHITECTURE.md);
no sandbox implementation exists yet.

## 1a. Container hardening (Phase 2)

All three Compose files (`docker-compose.yml`, `docker-compose.production.yml`,
`docker-compose.student.yml`) now apply:

| Control | Implementation |
|---------|----------------|
| Read-only root filesystem | `read_only: true` on app, worker, postgres, redis |
| Writable scratch space | Bounded `tmpfs` for `/tmp` (256 MB app/postgres/redis, 512 MB worker); app/worker writes to `/usr/src/app/cache` stay on the existing named cache volume |
| Linux capabilities | `cap_drop: [ALL]`; PostgreSQL/Redis add back only `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID` |
| Privilege escalation | `security_opt: ["no-new-privileges:true"]` |
| Network segmentation | App/worker/Postgres/Redis communicate over an internal backend network; app is the only service reachable from the host, bound to `127.0.0.1:${AP_PORT:-8080}` |
| Resource limits | `deploy.resources.limits` for CPU/memory/pids on all services; memory limits: app `2G`, worker `1G`, postgres `1024M`, redis `512M` |
| Existing guarantees preserved | Non-root `node` user (app/worker), no Docker socket, no host DB/Redis ports, existing `.env`, volumes, and data compatibility unchanged |

These controls reduce blast radius and resource-exhaustion risk but do **not**
isolate untrusted workflow code from worker secrets or the internal network.
Read-only root filesystem and tmpfs were verified in a disposable hardened
stack; backup/restore, `--no-stop`, and restart/persistence were verified on
the hardened Student stack (see
[`reports/PHASE_2_RUNTIME_TESTS.md`](../reports/PHASE_2_RUNTIME_TESTS.md)).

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
| Non-root container, shared kernel | App/worker run as `node` (uid 1000), and PostgreSQL/Redis processes run as uid 999; containers are not privileged, drop all capabilities (adding back only minimal volume-ownership capabilities for Postgres/Redis), enable `no-new-privileges`, use read-only root filesystems with bounded tmpfs, and mount no Docker socket. Host/kernel compromise and access from unsandboxed workflow code are still possible; no user-namespace remapping or seccomp customization added | Keep host patched, run only trusted images/workflows |
| Image/dependency vulnerabilities | The Phase 2 image applies OS updates and build-time runtime dependency patches (documented in `Dockerfile` and `scripts/patch-runtime-dependencies.sh`). The final ARM64 local image and the CI AMD64 scan report **0 fixable HIGH/CRITICAL** findings under the blocking Trivy 0.70.0 gate (`--ignore-unfixed`). Unfixed advisories and lower-severity findings are not covered by the gate and remain subject to periodic rescanning; patching upstream bundled runtime dependencies is fragile across upstream image updates | Rebuild and rescan on every base-image/dependency update; keep the blocking Trivy gate; do not publish publicly until a new independent pre-release audit approves it |
| Release pipeline only dry-run | The GitHub Actions release workflow was executed successfully in dry-run mode (multi-arch OCI archive with verified SBOM/provenance/checksums, no Docker Hub login/push) | Publication remains gated on explicit approval, tag/commit validation, green tests/scan, and a new independent pre-release audit |
| AMD64 runtime not executed locally | CI builds and scans the AMD64 image and dry-run builds the multi-arch OCI archive; a local AMD64 Buildx build and emulated Node x64 smoke test passed, but full-stack runtime E2E remains ARM64-only on the 8 GB Apple Silicon host | Validate AMD64 runtime in CI/staging on an AMD64 host before public release |
| Compose hardening not reflected in immutable upstream image | The app/worker images still start as configured by upstream; hardening is enforced by the Compose files and can be bypassed by an operator who runs the image without them | Use the repository Compose files; do not deploy with ad-hoc `docker run` bypassing hardening |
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
- [ ] Apply the repository Compose hardening (read-only rootfs, tmpfs, `cap_drop: [ALL]`, `no-new-privileges`, internal network, resource limits) and verify all four services become healthy
- [ ] Treat this build as private-pilot/trusted-single-org only; verify the blocking Trivy gate reports 0 fixable HIGH/CRITICAL, complete a new independent pre-release audit, and implement workflow sandboxing before any public release
