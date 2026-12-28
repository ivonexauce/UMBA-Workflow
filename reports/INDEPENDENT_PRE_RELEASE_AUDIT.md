# Independent Pre-Release Audit — UMBA Workflow

**Branch:** `feature/umba-workflow-rebrand`  
**Baseline commit audited:** `8be7be9e39cf180c46e7758c202091995ee82b08`  
**Remediation commit audited:** `5d9c62ad3be5fb957913e2a409ac06b2f95e05d0`  
**`main` verified unchanged:** `0596052fb6c0d0d8de06d6932a39b38e1c109631`  
**Audit date:** 2026-12-28  
**Auditor:** Independent Principal Software Architect / DevOps / Security / QA review

---

## A. Executive Decision

**Decision: `APPROVED FOR PRIVATE PILOT`**

This approval applies **only** to a private, trusted, single-organization pilot using the locally built image on ARM64/linux, with non-sensitive pilot data, no public internet exposure, and explicit acceptance of the known image vulnerability risk documented below. It does **not** authorize a public self-hosted release, Docker Hub publication, production deployment, or multi-tenant use.

The baseline branch was not release-ready. Confirmed defects in the Dockerfile health check, worker networking, Compose interpolation/overrides, backup script, release workflow, documentation, and website were fixed in `5d9c62ad3be5fb957913e2a409ac06b2f95e05d0`. After those fixes, local ARM64 functional, persistence, backup/restore, isolation, and documentation checks passed.

Remaining findings block public release and image publication: the local vulnerability scan reports **7 CRITICAL and 217 HIGH fixable advisories** (the blocking release gate therefore fails), the release workflow has **not run in CI**, and workflow execution remains **unsandboxed** (`AP_EXECUTION_MODE=UNSANDBOXED`). Those items are not waived by this decision.

---

## B. Scope, Constraints, and Method

### Scope audited

- `Dockerfile`, `.dockerignore`, `.env.example`, Compose files: `docker-compose.yml`, `docker-compose.student.yml`, `docker-compose.production.yml`
- Environment variable usage, package scripts/lockfile, backup/fetch scripts
- `deploy/Caddyfile` and branded email templates
- `.github/workflows/release.yml`
- All 10 `website/*.html` pages plus local assets/CSS/JS
- `README.md` and all `docs/*.md`
- Local runtime behavior in an isolated Student stack, including auth, workflows, webhooks, schedules, worker execution, persistence, reset, volume isolation, and backup/restore

### Constraints honored

- Worked exclusively on `feature/umba-workflow-rebrand`; `main` was not modified or merged.
- No Docker Hub publication, no release tags pushed, no Hostinger/Cloudflare/DNS changes, no production deployment, no UMBA Code changes.
- No credentials exposed in the report or committed. Local `.env` values were never printed.
- Main stack volumes/data were preserved (`umba_workflow_*`: baseline and post-audit `flows=1 users=1 runs=0`).
- Test resources were isolated using project `umba-workflow-student` and `umba_workflow_student_*` volumes; Student resources were removed with `down -v` after testing.
- The release workflow was never executed in publishing mode.

### Method

1. Read-only baseline audit of actual files and git state before edits.
2. Reproduced runtime defects and applied targeted fixes within the existing architecture, without changing upstream licensing/attribution or product structure.
3. Rebuilt and ran the ARM64 image in an isolated Student stack for end-to-end API/worker tests, restart persistence, backup/failure/restore tests, and reset/volume isolation tests.
4. Ran static/config/documentation/security validations and a local Trivy vulnerability scan.
5. Restored the main stack without deleting its volumes and re-verified health/data.

---

## C. Repository Integrity and Change Inventory

| Check | Result | Evidence |
|---|---|---|
| Branch | PASS | `git branch --show-current` = `feature/umba-workflow-rebrand` |
| Baseline commit | PASS | `8be7be9e39cf180c46e7758c202091995ee82b08`; remote feature branch matched baseline before push |
| `main` untouched | PASS | `git rev-parse main` = `0596052fb6c0d0d8de06d6932a39b38e1c109631` before and after remediation |
| Changes committed on feature branch | PASS | `5d9c62ad3be5fb957913e2a409ac06b2f95e05d0` (27 files; creates `website/logo.svg`) |
| Working tree | PASS | Clean after report commit; no secrets or test artifacts committed |
| Tracked `.env` | PASS | Only `.env.example` tracked; `.env` ignored and mode `0600` locally |
| Secrets in repo diff/files | PASS | No local `.env` secret values (`AP_ENCRYPTION_KEY`, `AP_JWT_SECRET`, `AP_POSTGRES_PASSWORD`) found in repository files or container logs |
| Docker Hub tags | PASS (pre-release state) | API reports `count=0`, `results=0` for `ivonexauceumba/umba-workflow` |
| Release tags pushed | PASS (not performed) | No `refs/tags/v0.1.0` on origin; no tags created |
| Prior completion report trusted | PASS (not trusted) | Baseline contradicted prior completion claims; this report is based on direct verification |

### Intentional remediation changes (`5d9c62ad`)

- `Dockerfile`: removed unconditional HTTP `HEALTHCHECK` override so the pinned upstream worker-aware health check is inherited; retained non-root `USER node`.
- `docker-compose.yml`, `docker-compose.student.yml`, `docker-compose.production.yml`: fixed worker internal API/Socket.IO URL to `http://app:80`, port interpolation to `${AP_PORT:-8080}`, Student image/volume isolation, and Production `UMBA_IMAGE` override while keeping the default pinned `ivonexauceumba/umba-workflow:0.1.0`.
- `scripts/backup.sh`: secure permissions (`umask 077`, dir `0700`, files `0600`), actual Compose volume auto-detection, `-f`/`--compose-file`, `--no-stop`, atomic temp files, failure cleanup, and EXIT-trap restart.
- `.github/workflows/release.yml`: validate/test/build-scan/publish jobs, dry-run default, tag validation, focused tests, blocking Trivy scan, publish-only login, multi-arch publish with provenance/SBOM. Not executed in CI.
- Documentation, `.env.example`, and all 10 website pages: corrected pre-release/unpublished claims, API/internal URL description, security limitations, tested scope, scan caveats, restore commands, `chmod 600 .env` guidance, HTML defects, broken links, and missing logo (`website/logo.svg`).

Historical `reports/DOCKER_DISTRIBUTION_AUDIT.md` was left unchanged; this report supersedes it for release readiness.

---

## D. Build, Runtime, Functional, and Backup Test Evidence

### Build and image verification (ARM64)

- Local image: `umba-workflow:local`, ID `sha256:29263c20bd8a4e12bcbbf8097fb2a562a93499429eddd9af1e3c5ce0202e0663`.
- Architecture: `arm64/linux`.
- Runtime user: `node`; app and worker container processes run as uid 1000.
- Inherited health check:
  `["CMD-SHELL", "[ \"$AP_CONTAINER_TYPE\" = \"WORKER\" ] && exit 0 || curl -fsS \"http://localhost:${AP_PORT:-80}/api/v1/health\" || exit 1"]`.
- Base manifest checks: `ghcr.io/activepieces/activepieces:0.95.0`, `pgvector/pgvector:0.8.0-pg16`, `redis:7.4-alpine`, `node:24-bookworm-slim` all publish `amd64` and `arm64` Linux manifests.

### Application, auth, and UI smoke

- `GET /api/v1/health` → HTTP 200 `{"status":"Healthy"}`.
- `GET /` → HTTP 200, `<title>UMBA Workflow`, landing page branded.
- `GET /logo.svg` → HTTP 200 `image/svg+xml`.
- SPA routes `/`, `/flows`, `/projects`, `/dashboard` → HTTP 200 HTML with `UMBA Workflow` title. Interactive browser click-through was not executed; workflow CRUD/ui-data behavior was verified through the API and SPA route smoke.

### Auth and registration (isolated Student stack)

- Fresh database before bootstrap: `users=0 projects=0 flows=0`.
- First sign-up auto-verified owner: `platformRole=ADMIN`, `verified=true`, token and `projectId` returned.
- Existing-owner sign-up rejected: HTTP 403 `AUTHORIZATION` (project-scoped).
- Sign-in: HTTP 200; bad password: HTTP 401 `INVALID_CREDENTIALS`.
- Unauthenticated flow access rejected: HTTP 403 `AUTHORIZATION` with project ID.
- Session JWT lifetime: `exp - iat = 604800` seconds (7 days).
- Logout: no server-side logout route (`POST /authentication/log-out` → 404); token remains valid after call, confirming client-side token clearing only.
- After reset (`down -v`), fresh owner bootstrap sign-up returned `platformRole=ADMIN`, `verified=true`.

### Workflow CRUD, webhook, failure reporting, schedule, and history

- Created webhook flow `jvOyK2tt4cHow2ONxqpfi` (`Audit Webhook Flow`); imported webhook trigger (`@activepieces/piece-webhook 0.3.2`), added CODE action, edited name and code, saved draft, published (`LOCK_AND_PUBLISH`), verified `status=ENABLED` and `publishedVersionId=j0sfe3oDP3sDfMKEfgokK`.
- `POST /api/v1/webhooks/{flowId}` with payload `{"message":"umba-audit"}` → HTTP 200 `{}`; run `f1mcepuGUoSANruMDMeSG` → `SUCCEEDED`; output contained edited code result `webhook-ok-v2` and payload.
- Created failing flow `zE7XRSsVx3ay3Icmf7JcI`; run reported `FAILED` with `failedStep.name=step_1` and message containing `intentional-audit-failure`; run details/logs API exposed the failure.
- Run history API returned both runs; later returned 5 runs after restart.
- Created schedule flow `piB3FqNl9nypY4ECZ3Hy9` with `every_x_minutes` `{minutes:1}`, published/enabled; scheduled worker run `GOPR3cckkFICnqC1w95BZ` → `SUCCEEDED` with output `schedule-ok`; run details exposed stages `trigger` and `step_1`.
- Worker connected through internal `http://app:80` Socket.IO path and executed webhook/schedule runs. Upstream log noise was observed (AI model catalog `invalid_key` for `vercel-gateway`; one-time poll timeout during initial 17,859-piece catalog sync), but subsequent polling and executions succeeded.

### Restart persistence

- Before restart: `flows=3 runs=3 users=1 projects=1`.
- `docker compose -f docker-compose.student.yml down` (no `-v`) then `up -d` → all four Student containers healthy.
- After restart: sign-in HTTP 200; flows=3; run history=5; webhook accepted and produced new run `pieK6oM7IHbvKSskq7qzT` `SUCCEEDED` with edited output and `after_restart` payload.
- Web UI served HTTP 200 with `UMBA Workflow` title after restart.

### Student reset and volume isolation

- Student volumes before reset: `umba_workflow_student_{postgres_data,redis_data,cache}` plus main volumes `umba_workflow_{postgres_data,redis_data,cache}`.
- `docker compose -f docker-compose.student.yml down -v` removed only Student containers/network/volumes; main volumes remained.
- Fresh Student `up -d` started healthy with empty DB (`users=0 projects=0 flows=0`); fresh owner bootstrap passed.
- Final Student cleanup removed Student stack/volumes. Main stack restarted with `docker compose up -d`; all four main containers healthy, host port `127.0.0.1:8080->80/tcp`, PostgreSQL/Redis/worker no host ports, data counts unchanged (`flows=1 users=1 runs=0`).

### Backup, failure handling, and restore

- Normal backup against Student stack into `/tmp/audit-backup` with `UMBA_BACKUP_DIR`:
  - Exit 0; generated `umba-workflow-20261228-215220.sql.gz`, `-postgres_data.tar.gz`, `-redis_data.tar.gz`, `-cache.tar.gz`.
  - Directory mode `drwx------` (`0700`); each archive mode `-rw-------` (`0600`).
  - All archives passed `gzip -t`; tar listings readable; SQL dump contained expected schema/data.
  - Stack restarted and healthy after backup.
- Simulated archive failure (fake `docker` wrapper returning failure on `tar`):
  - Script exited 1, printed `ERROR: backup failed; removing incomplete archive set.`
  - Incomplete backup directory was empty (no partial archives left).
  - EXIT trap restarted the Student stack and all four services became healthy; data intact (`flows=3`, `runs=6`).
- SQL dump restore into a disposable `pgvector/pgvector:0.8.0-pg16` container with role `umba_workflow` created:
  - `RESTORE_EXIT=0`, zero stderr lines, container removed after test.
  - Restored counts: `users=1`, `projects=1`, `flows=3`, `versions=3`, `runs=6` (`5 SUCCEEDED`, `1 FAILED`).
- Full-volume restore and `--no-stop` runtime modes were reviewed but **not executed**; documented as such in `docs/BACKUP_AND_RESTORE.md` and `docs/LOCAL_TESTING.md`.

### Documentation, website, Caddy, and release workflow checks

- Compose config validation: base, Student, Production default, Production with `UMBA_IMAGE=umba-workflow:local` all pass `docker compose ... config -q`.
- Production rendered default image: `ivonexauceumba/umba-workflow:0.1.0`; host port `127.0.0.1:8080`; no DB/Redis host ports.
- `.github/workflows/release.yml` parses with Ruby Psych (`RELEASE_YAML_OK`).
- `bash -n scripts/backup.sh` and `scripts/fetch-embed-sdk.sh` pass.
- Caddy `caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile` → exit 0, `Valid configuration` (static validation only; no live TLS/DNS deployment).
- Website validator: 10 HTML files, 0 HTML errors, 0 broken local links; local search confirmed no instructions claiming unpublished tags exist for immediate pull.
- Docs link validation: 0 broken local links.
- `git diff --check` clean; `website/logo.svg` valid XML.

---

## E. Edition, Platform, Deployment, and Release Readiness

### Student Edition

- Clean install/startup/restart/persistence/reset/volume isolation: verified on macOS ARM64 with isolated `umba-workflow-student` project and `umba_workflow_student_*` volumes.
- Services healthy, app on `127.0.0.1:8080`, no DB/Redis host ports, worker processes webhook and schedule flows, fresh bootstrap works.
- Backups target Student stack with `-f docker-compose.student.yml`; auto-detected Student volumes verified.
- Readiness: **Private pilot ready** on ARM64 with documented limits; AMD64 runtime not validated.

### Production Compose / Business Edition

- Config validates with default pinned image and with source-built override `UMBA_IMAGE=umba-workflow:local`.
- Shares project/volumes with base Compose by design; docs warn not to run both stacks simultaneously. Student is isolated.
- Caddyfile valid for `workflow.umbaconsulting.com` → `127.0.0.1:8080`; HTTPS/TLS live deployment not performed.
- Default image `ivonexauceumba/umba-workflow:0.1.0` is **not published**; default pull/start would fail until controlled publication. Pre-release docs now correctly show source-built override.
- Production deployment: **NOT RUN** (explicitly out of scope/forbidden). Upgrade/rollback procedures documented; not executed against production.

### Release workflow and Docker Hub

- Workflow is prepared with:
  1. `validate` (manual dispatch defaults `publish=false`; tag/format/platform validation; computes tags)
  2. `test` (frozen Bun install, Tailwind check, 4 focused test files, web build)
  3. `build-scan` (linux/amd64 build, blocking Trivy 0.70.0 HIGH/CRITICAL fixable scan, SARIF artifact)
  4. `publish` (multi-arch build; logs in and pushes only when publish=true; provenance/SBOM enabled)
- **CI status: NOT RUN.** No dry-run, scan job, SBOM/provenance attestation, or multi-arch CI build has executed.
- **Docker Hub: NOT PUBLISHED.** Verified 0 tags. No `v0.1.0` tag exists on origin.
- **Readiness for controlled release: NOT READY.** The blocking local scan fails policy and publication must remain blocked until findings are resolved and a CI dry-run passes.

### Platform matrix

| Platform / scope | Status | Evidence |
|---|---|---|
| ARM64 runtime (local) | PASS | Image built/tested on Apple Silicon ARM64; Student E2E, restart, backup, reset passed |
| AMD64 runtime | NOT RUN | No AMD64 execution performed; CI build/scan prepared but not executed |
| Multi-platform config | PASS | Base images have amd64/arm64 manifests; Compose/Dockerfile arch logic; workflow targets both |
| Multi-platform image build/publish | NOT RUN | Only local ARM64 image built; CI publish not executed |
| Caddy config | PASS | `caddy validate` static config valid |
| Production deployment | NOT RUN | Not performed; Docker Hub image unpublished |

---

## F. Security Assessment

### Execution mode and isolation — CRITICAL limitation

- `AP_EXECUTION_MODE=UNSANDBOXED` is the only mode configured. Workflow code executes in the worker process with access to worker environment/secrets, internal Compose network, PostgreSQL/Redis, and shared cache volume.
- App/worker containers run as non-root `node` (uid 1000); no privileged mode, no added Linux capabilities, no host PID/network mode, no Docker socket mounted.
- PostgreSQL/Redis containers are not privileged and mount no Docker socket; their service processes run as uid 999 (Postgres/Redis image defaults) and expose no host ports.
- This does not isolate workflows from each other or worker secrets. **Trusted single-organization use only; not safe for untrusted workflow authors or public multi-tenant service.**

### Authentication, registration, sessions

- No default admin credentials; first account bootstraps owner and is auto-verified when SMTP is not configured (`platformRole=ADMIN`, `verified=true` verified).
- Existing-owner sign-up rejected 403 after bootstrap; no config flag exists to lock registration before first owner. Mitigation: bootstrap owner immediately before exposure, then set registration to invite-only/disabled.
- Bad password rejected 401; unauthenticated project flow access rejected 403; JWT lifetime 7 days.
- Logout is client-side only; tested endpoint 404 and token remains valid until expiry. Documented in security docs/website.
- Webhook endpoint accepts public requests by design when flow configured/enabled; no extra auth observed in default `authType=none` test configuration. Operators must protect/validate webhook URLs and payloads.

### Secrets and backups

- `.env` is gitignored; `.env.example` contains placeholders only; security docs/README/website now instruct `chmod 600 .env`; local `.env` set to `0600` during audit.
- `.env` secret values (`AP_ENCRYPTION_KEY`, `AP_JWT_SECRET`, `AP_POSTGRES_PASSWORD`) were not found in repo files or main container logs. `AP_*` keys are stored in env file; app encryption key protects stored connection credentials per upstream behavior.
- Backup script sets `umask 077`, backup dir `0700`, archives `0600`; archives contain database/volume secrets and are **not encrypted by the script**. Operators must keep private and encrypt off-server copies. Backup failure cleanup and restart verified.

### Network, Caddy, and telemetry

- App bound `127.0.0.1:${AP_PORT:-8080}:80`; PostgreSQL/Redis/worker have no host port mappings in all three Compose files. Worker reaches app internally at `http://app:80`.
- Caddy terminates HTTPS externally and proxies to `127.0.0.1:8080`; config validates. No Caddy service in Compose by design; live TLS not tested.
- Product telemetry disabled in config: `/api/v1/flags` showed `POSTHOG_PROJECT_TOKEN:null`; `AP_TELEMETRY_ENABLED=false`.
- Outbound upstream dependencies remain despite telemetry off: `/api/v1/flags` showed `PIECES_SYNC_MODE:"OFFICIAL_AUTO"`, `CLOUD_AUTH_ENABLED:true`, raw `THEME.websiteName` still Activepieces; worker logs show cloud piece-catalog sync and `cdn.activepieces.com` model-catalog access. Firewall egress restriction is needed for offline/restricted deployments.

### Image and dependency vulnerabilities — RELEASE BLOCKER

Local `aquasec/trivy:0.70.0 image --scanners vuln --severity CRITICAL,HIGH --ignore-unfixed` scan of `umba-workflow:local`:

- **7 CRITICAL** and **217 HIGH** fixable advisories (224 total).
- CRITICAL examples include:
  - `@simple-git/argv-parser 1.1.1` → `2.0.1` (`CVE-2026-102829`)
  - `simple-git 3.36.0` → `4.0.1` (`CVE-2026-102828`)
  - `fast-xml-parser 5.2.5` → `5.3.5`/`4.5.4` (`CVE-2026-25896`)
  - `tar 6.2.1`/`7.5.9` → `7.5.19` (`CVE-2026-59873`, 2 critical findings)
  - Go stdlib in `esbuild` binaries (`CVE-2025-68121`, 2 critical findings)
- High findings concentrated in `tar` (64), `stdlib` (58), `linux-libc-dev` (45), plus `libexpat1`, `brace-expansion`, `engine.io`, `ws`, `fast-xml-parser`, `minimatch`, and others.
- The release workflow's blocking Trivy gate will fail on this image. Public image publication is blocked until upstream/base and bundled dependencies are remediated and the scan gate passes.

### Security findings summary

| Area | Status | Notes |
|---|---|---|
| Unsandboxed workflow execution | BLOCKED for public/multi-tenant | Trusted single-org/private pilot only |
| Image/dependency vulnerabilities | BLOCKED for publication | 7 CRITICAL / 217 HIGH fixable; blocking gate fails |
| Secrets/container logs | PASS with guidance | No secrets in logs/repo; `.env` `0600`; backups need external encryption |
| Network exposure | PASS | App localhost; DB/Redis/worker internal only |
| Container privileges/socket | PASS | Non-root app/worker; non-privileged; no added caps/socket |
| Auth/session/logout | PASS with documented limits | Bootstrap/owner, 401/403, 7-day JWT; client-side logout only |
| Registration pre-bootstrap lock | LIMITATION | No flag before first owner; bootstrap before exposure |
| Supply chain/release provenance | NOT RUN | CI dry-run/scan/SBOM/provenance unexecuted |
| Upstream outbound dependencies | LIMITATION | Catalog sync/CDN/OAuth endpoints still contacted despite telemetry off |

---

## G. Test Status Matrix

Status values are exactly `PASS`, `FAIL`, `BLOCKED`, or `NOT RUN`.

| Test / check | Status | Evidence |
|---|---|---|
| Branch/main integrity and baseline verification | PASS | `feature/umba-workflow-rebrand`; `main` `0596052` unchanged |
| Compose config: base/Student/Production default/local override | PASS | All four `docker compose config -q` pass |
| Docker image build/local ARM64 runtime | PASS | Image `sha256:29263…`, arm64/linux, user `node`, worker health check inherited |
| App startup, branding, health, SPA routes | PASS | `/` title `UMBA Workflow`, `/logo.svg` 200, `/api/v1/health` Healthy, SPA routes 200 |
| Fresh owner bootstrap | PASS | Fresh DB empty; first sign-up `ADMIN`, `verified=true`; reset bootstrap also passed |
| Registration restriction after owner | PASS | Repeat owner sign-up HTTP 403 |
| Sign-in, bad password, unauth access, JWT expiry | PASS | 200 / 401 `INVALID_CREDENTIALS` / 403 / `exp-iat=604800` |
| Logout behavior | PASS | No server endpoint (404); client-side token clear documented |
| Dashboard UI route smoke | PASS | `/flows`, `/projects`, `/dashboard` return 200 UMBA Workflow HTML |
| Interactive browser click-through E2E | NOT RUN | No browser automation executed; API/SPA smoke used |
| Workflow create/edit/save/publish | PASS | Flow `jvOyK2…`; draft edits persisted; `LOCK_AND_PUBLISH` produced `publishedVersionId` |
| Webhook trigger + worker execution | PASS | Run `f1mcepu…` `SUCCEEDED`, output `webhook-ok-v2` + payload |
| Failure reporting and run logs | PASS | Failing flow run `FAILED`, `failedStep=step_1`, `intentional-audit-failure` present |
| Schedule trigger + worker execution | PASS | Run `GOPR3cc…` `SUCCEEDED`, output `schedule-ok`, steps `trigger`/`step_1` |
| Run history/details API | PASS | History lists runs; detail includes steps/logs |
| Restart persistence (Student `down`/`up -d`) | PASS | Flows 3, runs persisted, new run `pieK6o…` `SUCCEEDED` after restart |
| Student clean install/reset/volume isolation | PASS | `down -v` removed only Student volumes; fresh DB and bootstrap passed |
| Main stack preserved/restored | PASS | Main volumes intact; healthy; `flows=1 users=1 runs=0` |
| Backup normal/archive perms/integrity | PASS | 4 archives, dir `0700`, files `0600`, gzip/tar valid, stack healthy |
| Backup failure cleanup/EXIT trap | PASS | Exit 1, empty partial dir, stack restarted healthy, data intact |
| SQL dump restore into disposable Postgres | PASS | Exit 0, 0 stderr, counts 1/1/3/3/6 restored |
| Full-volume restore | NOT RUN | Documented procedure; not executed |
| Backup `--no-stop` mode | NOT RUN | Reviewed/documented; not executed |
| Caddy configuration validation | PASS | `caddy validate` exit 0, `Valid configuration` |
| Website 10-page HTML/link/claims audit | PASS | 10 files, 0 HTML errors, 0 broken local links; no false pull claims |
| Docs links/claims accuracy | PASS | 0 broken local links; statuses reconciled with tests |
| Tailwind class check | PASS | Exit 0 |
| Focused web tests | PASS | 4 files, 37 tests passed |
| Production web build | PASS | `bun run build` exit 0 |
| Frozen dependency install in build | PASS | Docker build stage completed `bun install --frozen-lockfile` |
| Full `bun run typecheck` | FAIL | 985 pre-existing errors (646 TS2305, 42 TS2307, etc.); trimmed upstream baseline; not claimed as passing |
| Full `bun run lint` | FAIL | ESLint 8.57 `import/namespace` crash (`Missing required argument: node`); Tailwind sub-check passes |
| Trivy image vulnerability scan | FAIL | 7 CRITICAL + 217 HIGH fixable findings; blocking release gate fails |
| Secret scan / log sensitivity | PASS | No `.env` secret values in repo files or main logs; `.env` mode `0600` |
| Container privilege/network inspection | PASS | App/worker uid 1000 `node`; DB/Redis uid 999; no privileged/caps/socket; DB/Redis no host ports |
| Release workflow YAML validation | PASS | Ruby Psych parse OK |
| CI workflow dry-run/scan/SBOM/provenance execution | NOT RUN | Workflow not executed in CI |
| Docker Hub publication | NOT RUN | Verified `count=0`; no tags pushed |
| Production Compose default pull/start | BLOCKED | `ivonexauceumba/umba-workflow:0.1.0` unpublished |
| Production deployment / DNS / Hostinger / Cloudflare | NOT RUN | Explicitly out of scope/forbidden |
| Release tag creation/push | NOT RUN | Forbidden; no tag exists on origin |
| AMD64 runtime validation | NOT RUN | Only ARM64 local runtime tested |
| Multi-platform image build/publish | NOT RUN | CI publish path unexecuted |

---

## H. Findings, Release Blockers, Limitations, and Required Actions

### Defects fixed in remediation commit `5d9c62ad`

1. **Worker health check defect (high).** `Dockerfile` unconditionally replaced the upstream worker-aware health check with an HTTP probe; worker mode has no HTTP listener and became unhealthy. Fixed by inheriting upstream health check; verified worker healthy and `USER node` retained.
2. **Worker internal URL defect (high).** Workers were configured with the external browser URL from `.env`, preventing reliable internal API/Socket.IO communication. Fixed to `AP_FRONTEND_URL=http://app:80` in all Compose files; verified webhook/schedule execution and post-restart execution.
3. **Compose interpolation/isolation/override issues (medium-high).** Port interpolation `$AP_PORT` was not Compose-safe; Student needed isolated named volumes/image anchor; Production needed source-built override without losing pinned default. Fixed; config validated.
4. **Backup script reliability/confidentiality defects (high).** Hardcoded main-stack volume names and incomplete restart/failure handling risked backups/stack recovery; permissions were insufficient. Rewritten and verified including failure trap, archive permissions, volume detection, and clean SQL restore.
5. **Release workflow gaps (high).** Baseline workflow lacked dry-run default, validation, focused tests, blocking vulnerability scan, and safe publish-only credentials/provenance/SBOM. Rewritten; YAML valid; unexecuted.
6. **Documentation/website accuracy and integrity defects (medium).** Baseline contained false publication/pull claims, inaccurate lint/sandbox/backup/architecture statements, missing logo, malformed HTML, and broken docs links. Fixed across docs/website; validators pass.

### Remaining release blockers (public release / Docker Hub publication)

1. **Image vulnerability remediation required.** 7 CRITICAL and 217 HIGH fixable advisories remain in the pinned upstream base and bundled dependencies. Update upstream/base dependencies safely (or obtain an explicit risk decision outside this audit), rebuild, and make the blocking Trivy scan pass. Do not publish images while this gate fails.
2. **Release workflow has never executed.** Run the workflow in dry-run/non-publishing mode in CI against the candidate tag, verify test/build-scan/SARIF results, and confirm no credentials are referenced outside publish mode. Publishing remains prohibited until a reviewed dry-run passes.
3. **Unsandboxed execution precludes public/multi-tenant exposure.** Implement and verify workflow execution isolation before public or untrusted multi-user operation. Until then, enforce trusted single-organization/private-pilot constraints.

### Non-blocking limitations / preconditions

- AMD64 runtime has not been executed locally; validate on AMD64 before supporting that deployment.
- Full typecheck and full ESLint fail on pre-existing/trimmed-upstream issues; they are intentionally not release gates, and workflow/docs now state this truthfully. Do not claim they pass.
- Full-volume restore and `--no-stop` backup paths were not runtime-tested; validate before relying on them in production.
- Production deployment, DNS/TLS, and Docker Hub publication were not executed. Production Compose default image is unavailable until publication; source-built override is documented for evaluation only.
- No pre-first-account registration lock; bootstrap the owner before exposure and immediately restrict registration. Logout is client-side only; 7-day JWT remains valid until expiry.
- Product telemetry is off, but upstream piece catalog sync, CDN assets, and OAuth cloud endpoints remain outbound dependencies; restrict egress if required.
- Backup archives are unencrypted by the script and contain sensitive data; keep them private, encrypt off-server copies, and test restores.
- Worker startup logged upstream AI model catalog `ZodError` (`vercel-gateway`) and a one-time catalog-sync poll timeout; subsequent executions succeeded, but monitor logs in pilot.

### Required actions before pilot use

- Use only the source-built local image on validated ARM64 hosts (or restrict scope accordingly), with test/non-sensitive data and trusted operators/authors only.
- Do not expose the app publicly; keep `127.0.0.1` binding or an access-controlled private network/reverse proxy. Do not expose PostgreSQL/Redis.
- Generate unique secrets, `chmod 600 .env`, bootstrap the owner immediately, and restrict registration before inviting any user.
- Apply egress restrictions if upstream catalog/CDN calls are unacceptable; keep product telemetry off.
- Take backups with `./scripts/backup.sh` (Student: `-f docker-compose.student.yml`), verify archive permissions, keep copies private/encrypted, and test restores into an isolated instance.
- Stop pilot expansion and escalate if public exposure, production data, untrusted workflows, or image publication is requested; complete blockers above and re-audit first.

---

## I. Final Recommendation

The single decision for this audit is the private-pilot approval stated in **Section A**. It is a constrained approval for a trusted, non-public, ARM64 pilot only, based on the verified fixes in `5d9c62ad3be5fb957913e2a409ac06b2f95e05d0` and passing local tests.

Do **not** treat this audit as approval for public self-hosted release, Docker Hub publication, or production deployment. Those activities remain blocked by the failing vulnerability gate, unexecuted CI pipeline, and unsandboxed execution model until the remediation and re-audit steps in **Section H** are completed.
