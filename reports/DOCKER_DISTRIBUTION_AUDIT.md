# Docker Distribution Audit — UMBA Workflow

**Branch:** `feature/umba-workflow-rebrand`  
**Commit:** `3e7f759`  
**Audit date:** Mon Dec 28 2026  
**Auditor:** Principal Software Architect / Senior DevOps / Security Engineer

## 1. Executive Summary

The UMBA Workflow repository is a rebrand of Activepieces Community Edition v0.95.0 with a public landing page, UMBA-branded UI, Docker Compose deployment, and documentation. The working tree is clean on `feature/umba-workflow-rebrand`. The project is structurally sound for Docker distribution but requires:

- A production-grade multi-stage Dockerfile (current one is a build-stage overlay onto upstream image)
- Student (`docker-compose.student.yml`) and Business (`docker-compose.production.yml`) Compose configurations
- A public-facing product website at `workflow.umbaconsulting.com`
- GitHub Actions pipeline for Docker Hub publication (prepared, not executed)
- Security review of `AP_EXECUTION_MODE=UNSANDBOXED`
- Local testing on Apple Silicon M2 (8 GB RAM)

## 2. Repository Inventory

| Path | Status | Notes |
|------|--------|-------|
| `Dockerfile` | Present | Multi-stage: web build → overlay onto `ghcr.io/activepieces/activepieces:0.95.0`. No `USER` directive (runs as root in runtime stage). |
| `docker-compose.yml` | Present | Single Compose file: app, worker, postgres, redis. App binds `127.0.0.1:8080:80`. Named volumes. Health checks. No Caddy service. |
| `.dockerignore` | Present | Ignores `.env`, `node_modules`, `dist`, `backups`, `packages/ee/embed-sdk`, `brand`. |
| `.env.example` | Present | Placeholders only. `AP_POSTHOG_PROJECT_TOKEN=` blank, `AP_TELEMETRY_ENABLED=false`. `AP_PORT=8080`. |
| `.gitignore` | Present | Ignores `.env`, `packages/ee/`, `brand/`, `backups/`. |
| `package.json` | Present | Root workspace with `bun` v1.5.0. Scripts for build/test/typecheck/lint/backup/compose. |
| `README.md` | Present | Rebranded UMBA Workflow. Quick start with Docker Compose. |
| `NOTICE.md` | Present | Upstream MIT attribution, Enterprise SDK license notice. |
| `LICENSE` | Present | MIT with UMBA copyright addition. |
| `docs/DEPLOYMENT.md` | Present | VPS deployment, HTTPS/Caddy, owner setup, backup/restore, rollback. |
| `docs/LOCAL_DEVELOPMENT.md` | Present | Bun-based local web dev. |
| `deploy/Caddyfile` | Present | Reverse proxy for `workflow.umbaconsulting.com` → `127.0.0.1:8080`. |
| `deploy/emails/` | Present | 12 branded email HTML templates with UMBA footer. |
| `scripts/backup.sh` | Present | PostgreSQL dump + named volume archives to `backups/`. |
| `scripts/fetch-embed-sdk.sh` | Present | Sparse-clones upstream tag 0.95.0 `packages/ee/embed-sdk` + `packages/ee/LICENSE`. |
| `reports/` | Missing | Needs `DOCKER_DISTRIBUTION_AUDIT.md` (this file). |
| `.github/` | Missing | No GitHub Actions workflows. |
| `docker-compose.student.yml` | Missing | Required for student edition. |
| `docker-compose.production.yml` | Missing | Required for business edition. |
| `website/` | Missing | Product website for `workflow.umbaconsulting.com`. |
| `docs/DOCKER.md` | Missing | Required. |
| `docs/STUDENT_INSTALLATION.md` | Missing | Required. |
| `docs/PRODUCTION_DEPLOYMENT.md` | Missing | Required. |
| `docs/DOCKER_HUB_RELEASE.md` | Missing | Required. |
| `docs/SECURITY.md` | Missing | Required. |
| `docs/BACKUP_AND_RESTORE.md` | Missing | Required. |
| `docs/LOCAL_TESTING.md` | Missing | Required. |
| `reports/DOCKER_LOCAL_TEST_REPORT.md` | Missing | Required. |

## 3. Dockerfile Audit

**Current Dockerfile** (`Dockerfile`, 64 lines):

**Strengths:**
- Multi-stage build (`web-build` → runtime overlay)
- Pinned upstream base image `ghcr.io/activepieces/activepieces:0.95.0`
- Pinned Bun v1.5.0
- BuildKit cache mount for `bun install`
- Fetches Enterprise embed SDK at build time (not committed)
- Copies branded email templates into runtime image
- `ARG AP_BASE_IMAGE` for override

**Weaknesses / gaps:**
1. **No `USER` directive** — runtime stage runs as root (upstream image default). Should use non-root user where compatible.
2. **No health check in Dockerfile** — health check is only in Compose.
3. **No explicit `ENTRYPOINT`/`CMD`** — relies on upstream image's entrypoint.
4. **No `.dockerignore` for `reports/` or `website/`** — these new directories should not be copied into the image.
5. **Arch detection only handles x86_64/aarch64** — adequate but should document ARM64/AMD64 support explicitly.
6. **No `HEALTHCHECK` instruction** in the image itself.
7. **No security scanning step** integrated.

**Compatibility:** The upstream `activepieces:0.95.0` image is a Node.js-based API server listening on port 80. The web bundle overlay replaces `dist/packages/web`. This is compatible with the existing architecture.

## 4. Docker Compose Audit

**Current `docker-compose.yml`:**

**Strengths:**
- `name: umba-workflow` — isolated project naming
- App bound to `127.0.0.1:${AP_PORT:-8080}:80` — localhost only, not public
- PostgreSQL and Redis have **no host port mapping** — private to internal network
- Named volumes: `umba_workflow_postgres_data`, `umba_workflow_redis_data`, `umba_workflow_cache`
- Health checks on all 4 services
- `stop_grace_period: 705s` on worker
- `depends_on` with `service_healthy` conditions
- `restart: unless-stopped`

**Weaknesses / gaps:**
1. **Single Compose file** — no separation between student and business editions
2. **No Caddy service** — HTTPS reverse proxy is external (documented, not in Compose)
3. **App image is `umba-workflow:local`** (built locally) — business edition should use published `ivonexauceumba/umba-workflow` image
4. **No resource limits** — important for 8 GB M2 Mac
5. **No secrets mechanism** — secrets via `.env` file only (acceptable for self-hosted)

## 5. Environment Configuration Audit

**`.env.example`:**
- ✅ Placeholders only (no real secrets)
- ✅ `AP_POSTHOG_PROJECT_TOKEN=` blank (telemetry off by default)
- ✅ `AP_TELEMETRY_ENABLED=false`
- ✅ `AP_FRONTEND_URL=http://localhost:8080` default
- ✅ `AP_PORT=8080` documented as host publish port
- ✅ `AP_EXECUTION_MODE=UNSANDBOXED` — **security flag requiring review**

**`.env` (local, uncommitted):**
- Contains real secrets (encrypted key, JWT secret, postgres password)
- Correctly gitignored — **not committed**

## 6. Branding & Frontend Audit

**Brand palette:** purple `#8142E3`, ink `#020618`, white `#FFFFFF`, dark accent `#B99AFF`

**Brand assets:** `brand/logo-pack/` with light/dark SVG, PNG (512-2048), ICO, JPG, WebP variants

**Frontend:**
- Landing page at `/` with hero, reimbursement example, capabilities, get-started
- Client-side normalization of upstream `THEME` flag to UMBA branding
- `flags-api.ts` normalizes upstream privacy/terms URLs to UMBA URLs
- Telemetry disabled (blank PostHog token)
- Emails branded under `deploy/emails/` with UMBA wordmark

**Upstream attribution preserved:**
- `NOTICE.md`, `LICENSE`, landing page "Built on Activepieces" link
- `cdn.activepieces.com/pieces` icons, `secrets.activepieces.com` OAuth, `cloud.activepieces.com` retained as functional exceptions
- `@activepieces/*` package names retained

## 7. Upstream Integration & Licensing

**Base:** Activepieces Community Edition v0.95.0 (MIT License)  
**Base image:** `ghcr.io/activepieces/activepieces:0.95.0`  
**Enterprise embed SDK:** Fetched at build time from upstream tag 0.95.0, not committed, Enterprise license applies

**Attribution preserved:**
- `NOTICE.md` with full third-party notices
- `LICENSE` with UMBA copyright addition + upstream MIT
- Landing page footer: "Built on Activepieces" linking to upstream
- Package names `@activepieces/*` unchanged
- Raw server `/api/v1/flags` still contains upstream URLs (client-normalized)

## 8. Security Review — Key Findings

| Concern | Status | Details |
|---------|--------|---------|
| `AP_EXECUTION_MODE=UNSANDBOXED` | ⚠️ REVIEW REQUIRED | Workflow code execution is NOT sandboxed. Untrusted workflows can execute arbitrary code. Do not expose as public multi-tenant. |
| Default admin credentials | ✅ None | First account created becomes owner; no default credentials. |
| First-owner bootstrap | ✅ Documented | First sign-up is privileged; must be done before public exposure. |
| Registration restrictions | ⚠️ Partial | Documented in DEPLOYMENT.md; no config flag to disable before first account. |
| Secrets in logs | ✅ None known | `.env` not committed; no secret logging identified. |
| Database exposure | ✅ Private | PostgreSQL has no host port mapping. |
| Redis exposure | ✅ Private | Redis has no host port mapping. |
| Reverse proxy | ✅ Caddyfile | Terminates HTTPS at `127.0.0.1:8080`. |
| `AP_FRONTEND_URL` | ✅ Configurable | Derives OAuth callbacks, webhook URLs, form URLs. |
| Non-root container | ❌ Gap | Dockerfile has no `USER` directive. |
| Image vulnerability scan | ❌ Gap | Not integrated. |

## 9. Missing Deliverables (from assignment)

1. `reports/DOCKER_DISTRIBUTION_AUDIT.md` — **this file**
2. `docker-compose.student.yml` — student local testing Compose
3. `docker-compose.production.yml` — business production Compose
4. Website for `workflow.umbaconsulting.com` (multiple pages)
5. `docs/DOCKER.md`, `docs/STUDENT_INSTALLATION.md`, `docs/PRODUCTION_DEPLOYMENT.md`, `docs/DOCKER_HUB_RELEASE.md`, `docs/SECURITY.md`, `docs/BACKUP_AND_RESTORE.md`, `docs/LOCAL_TESTING.md`
6. `.github/workflows/` — GitHub Actions for Docker Hub publication (prepared, not executed)
7. `reports/DOCKER_LOCAL_TEST_REPORT.md` — local test results

## 10. Proposed Changes (Implementation Plan)

### Phase Two — Website
Create a static website (HTML/CSS, no build step required) under `website/` with:
- Homepage with UMBA branding, hero, features, Docker CTA, student/business pathways
- Docker deployment page with pull command, Compose install, config, storage, backup, troubleshooting
- Student Edition guided installation
- Business Edition VPS + Caddy + HTTPS + backups
- Documentation, Release notes, Troubleshooting, Architecture, Security, About pages
- Clear pre-release state notice (no false claims of published images)

### Phase Three — Docker Distribution
- Production Dockerfile with non-root user, health check, explicit CMD
- Multi-arch support (AMD64 + ARM64)
- No credentials embedded

### Phase Four — Docker Compose
- `docker-compose.student.yml` — local testing, isolated, persistent volumes, no production creds
- `docker-compose.production.yml` — published image, app+worker, postgres+redis, Caddy reverse proxy, secrets via env file

### Phase Five — Security
- Document `AP_EXECUTION_MODE=UNSANDBOXED` implications
- Registration control guidance
- No default credentials
- Security documentation

### Phase Six — GitHub Actions
- Prepare `.github/workflows/release.yml` for Docker Hub publication
- AMD64 + ARM64 builds, security scans, provenance/SBOM
- Tags: `0.1.0`, `latest` (stable only), `student`, `beta`
- **Do not execute publishing**

### Phase Seven — Local Testing
- ARM64 image build on M2 Mac
- Container startup, health endpoints, workflow CRUD, backup/restore
- Resource-aware (8 GB RAM)

### Phase Eight — Documentation
- All required docs with copyable commands
- Clearly distinguish Built / Tested / Published / Deployed

## 11. Constraints Honored

- ✅ Work exclusively in UMBA Workflow repository
- ✅ Do not modify UMBA Code or other UMBA product repositories
- ✅ Preserve existing architectural decisions and functionality
- ✅ Do not rewrite the application unnecessarily
- ✅ Do not replace the Activepieces-based engine
- ✅ Preserve upstream licensing and attribution
- ✅ Do not merge into main
- ✅ Do not publish images to Docker Hub
- ✅ Do not deploy to Hostinger or change DNS
- ✅ Do not expose secrets or commit credentials
- ✅ Do not claim tests passed without executing
