# Phase 2 Runtime Tests — UMBA Workflow

**Date:** 2026-12-30  
**Branch:** `feature/umba-workflow-rebrand`  
**Host:** Apple Silicon macOS (ARM64), 8 GB RAM, Docker VM ~4 GB / 8 CPUs  
**Test image:** local-only `umba-workflow:phase2-test` (Phase 2 hardened image)  
**Phase 1 decision (unchanged):** `APPROVED FOR PRIVATE PILOT` (ARM64 only)  
**Public release decision:** NOT APPROVED — a new independent pre-release audit is required.

## 1. Scope, isolation, and safety

Runtime tests were executed only against disposable Student Edition stacks
(`umba-workflow-student-*`, volumes `umba_workflow_student_*`, host port
`127.0.0.1:18081` via a temporary override file) built from the local
`umba-workflow:phase2-test` image. The existing private-pilot stack and its
volumes (`umba_workflow_postgres_data`, `umba_workflow_redis_data`,
`umba_workflow_cache`) were not modified or deleted; the main stack remained
running and healthy.

No images were pushed or tagged, no deployment occurred, and no DNS,
Cloudflare, or public-exposure changes were made. Secrets used in the
disposable stack were generated test values only and are not committed.

After testing, the disposable Student stack and its volumes were removed with
`docker compose -f docker-compose.student.yml -f <override> down -v --remove-orphans`
plus explicit removal of the three `umba_workflow_student_*` volumes (Compose
skipped them because they predated the recreated override), and the temporary
override file was deleted. Only the three main volumes remained, and the main
stack still reported `{"status":"Healthy"}` at `http://127.0.0.1:8080/api/v1/health`.

## 2. Compose validation and hardening checks

`docker compose -f <file> config -q` passed for all three Compose files
(`docker-compose.yml`, `docker-compose.production.yml`,
`docker-compose.student.yml`) after the Phase 2 hardening and the memory-limit
tuning described in §3.

A disposable hardened Student stack was launched and inspected/verified for:

| Control | Verified behavior |
|---------|-------------------|
| Read-only root filesystem | `read_only: true` on app, worker, postgres, redis; writes outside tmpfs/volumes fail as expected |
| Writable `/tmp` tmpfs | `/tmp` writable with configured size (256 MB app/postgres/redis, 512 MB worker); `noexec,nosuid,nodev` |
| Dropped capabilities | `cap_drop: [ALL]` on all services; PostgreSQL and Redis add back only `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID` |
| Privilege escalation | `security_opt: ["no-new-privileges:true"]` on all services |
| Network isolation | Internal-only `backend` network for app/worker/postgres/redis; only app published on `127.0.0.1:${AP_PORT:-8080}`; postgres/redis have no host ports |
| Resource limits | `deploy.resources.limits` applied (CPU/memory/pids) on all services |
| Non-root users | App/worker run as `node` (uid 1000); postgres/redis run as their image users; cache directory writable by app/worker |
| Health checks | All services reached healthy state; app `/api/v1/health` returned `{"status":"Healthy"}` |
| Code-step E2E | A flow containing a Code step executed successfully in the hardened disposable stack |

These checks confirm the hardening preserves normal application operation,
including cache writes, database/Redis startup, worker execution, and backup
tooling.

## 3. Resource-limit tuning (final Phase 2 Compose configuration)

Initial hardening set app memory to `1536M` and worker to `1536M` in all three
Compose files. During runtime tests under startup/seeding load, the app
container at `1536M` crashed with:

```
FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory
```

Node reported `heap_size_limit_mb` of only `864` at the 1.5G cgroup limit
(Node sizes its V8 heap from the cgroup limit), which was insufficient during
startup/piece-catalog seeding. Observed app heap use reached ~874 MB and RSS
~1.09 GB while healthy at 2G.

Final limits applied consistently to `docker-compose.yml`,
`docker-compose.production.yml`, and `docker-compose.student.yml`:

| Service | Previous Phase 2 limit | Final limit |
|---------|------------------------|-------------|
| app | `1536M` | **`2G`** |
| worker | `1536M` | **`1G`** |
| postgres | `1024M` | `1024M` (unchanged) |
| redis | `512M` | `512M` (unchanged) |

After the change the disposable app restarted cleanly (`Restarts=0`,
`Health=healthy`) with restored data intact. The memory values are Compose
limits only; no volumes, ports, `.env` handling, or application behavior were
changed.

## 4. Backup and restore

All backup/restore tests ran against the disposable hardened Student stack
using `scripts/backup.sh` with explicit Compose file selection
(`-f docker-compose.student.yml -f <override>`).

### 4.1 Default stop-mode backup

- `scripts/backup.sh` exited `0`.
- Stack returned to healthy state after the automatic restart.
- Backup directory was mode `0700`; archive files were mode `0600`.
- Produced gzip/tar archives validated successfully (SQL dump and volume
  archives readable).

### 4.2 Full-volume restore into reinitialized Student volumes

The Student volumes were wiped/reinitialized, then restored from the backup
archives. Verification:

| Check | Result |
|-------|--------|
| Restored volume contents | `postgres_data=1860`, `redis_data=5`, `cache=295` files/entries |
| API sign-in | HTTP `200` |
| Restored flow | Present (`P2 student restore test flow`) |
| Restored test-step execution | Run `9L1vlNCh2ynEL1Dj14N2M` reached `SUCCEEDED` with output `{"restored": true, "sum": 5}` |

This verifies the Phase 2 Compose hardening did not break volume/backup
compatibility and that full-volume restore yields a working application,
database, and worker.

### 4.3 Online `--no-stop` backup

- `scripts/backup.sh --no-stop` exited `0`.
- App/worker/postgres/redis container IDs and `StartedAt` timestamps were
  unchanged (no restart).
- Stack remained healthy.
- Archive validated; SQL dump contained 90 `COPY public.` blocks.

### 4.4 Restart and persistence

- `docker compose restart`: stack recovered healthy; database counts
  preserved (`user=1`, `flow=1`, `flow_run=2`).
- `docker compose down` followed by `up -d` **without** `-v`: counts,
  sign-in, flow presence, and the restored test-step run result were all
  preserved.

## 5. Interactive browser test

### 5.1 Tooling

- Local Google Chrome `159.0.8154.113`, headless, driven directly over the
  Chrome DevTools Protocol (CDP) via Python `websockets` `15.0.1`.
- No Playwright, Selenium, or Puppeteer was installed.
- The test script (`/tmp/p2tools/cdp_browser_test.py`) and evidence
  (`/tmp/phase2-evidence/browser/`) are temporary local test artifacts and are
  not committed. Screenshots: `01-landing.png`, `02-signin.png`,
  `03-post-signin.png`, `04-flows.png`, `05-builder.png`, plus
  `browser-test-report.json`.

### 5.2 Obstacles encountered and resolution

Earlier browser runs failed because the disposable Student app was overloaded
under host contention (8 GB host; unrelated containers using CPU/memory):

- At `1536M`, the app hit V8 heap OOM (§3). Increasing to `2G` kept it healthy.
- Stale/overdue BullMQ `pieces-sync` repeat jobs restored into Student Redis
  (pattern `2 */1 * * *`) continuously ran piece metadata installation
  (`[pieceMetadataService#create] Piece version installed`), driving app CPU
  to ~100–176%, heap ~874 MB / RSS ~1.09 GB, slow 1.5–4.5 s responses, and
  occasional Redis socket timeouts. An earlier run failed with health/landing
  timeouts, sign-in body wait timeout, and builder flow-name not rendered.
- Mitigation on the **disposable test stack only**: cleared Student Redis
  (`FLUSHALL`), restarted app/worker, and set `AP_PIECES_SYNC_MODE=NONE` in the
  temporary override (app log: `Piece sync service is disabled`), then stopped
  the disposable Student worker for the UI-only browser run. No product
  default was changed; main stack was not touched.
- During cleanup under host load, Student PostgreSQL logged one recovery cycle
  after host contention; it recovered and the final browser run completed
  normally.

### 5.3 Final browser result — PASS

Final run: `2026-12-30T08:52:06Z` → `2026-12-30T08:54:11Z`; report
`overall: PASS` (`/tmp/phase2-evidence/browser/browser-test-report.json`).

| Step | Result |
|------|--------|
| Landing page `GET /` | `200`, title `UMBA Workflow`, branded landing content present (`hasUmbaBrand=true`) |
| Unauthenticated protected route | Redirected to `/sign-in`; email, password, submit button, and sign-up switch present |
| UI sign-in (existing disposable user `p2restore@example.com`) | Left sign-in page, landed on `/projects/M0fAOAMWNxdl7U5TVQr2g/automations` with authenticated app shell |
| Project automations listing | Flow `P2 student restore test flow` found (`flowNameFound=true`) |
| Builder route `/projects/M0fAOAMWNxdl7U5TVQr2g/flows/P3mygea5RcAjCwD2GrCHt` | Loaded (`loaded=true`), builder canvas present (`hasCanvas=true`), flow name present (`hasFlowName=true`) |
| JavaScript exceptions | `0` |
| Network failures | `0` |
| Console errors / HTTP errors | 6 console entries, all `404` for `XHR /api/v1/platform-billing/info` |

Notes on benign observations:

- `GET /api/v1/platform-billing/info` returns `404` on the Community Edition
  backend; this is an optional upstream platform-billing endpoint absent in CE
  and did not break any tested flow. It is recorded as an observed non-fatal
  404, not a functional failure.
- The builder document title remained `UMBA Workflow` (not
  `Builder | UMBA Workflow`); the builder route, canvas, and flow name all
  rendered correctly. The final run passed with the flow-name/canvas checks.

## 6. AMD64 validation — local build/smoke only; full-stack runtime NOT RUN

- Local full-stack AMD64 runtime E2E was not executed on this host: it is an
  8 GB Apple Silicon (ARM64) machine with the Docker VM at ~4 GB, swap already
  ~6 GB used by unrelated containers, and < 9 GB disk free; running the
  emulated AMD64 app/worker stack in addition to the protected private-pilot
  stack was judged unsafe for host stability. No main-stack resources were
  risked.
- A local AMD64 Buildx build **succeeded**:
  `docker buildx build --platform linux/amd64 -t umba-workflow:phase2-amd64 --load .`
  → `BUILD_EXIT=0` (log: `/tmp/phase2-evidence/amd64/build.log`).
  Resulting local image: `Arch=amd64 Os=linux Size=579,549,728` bytes,
  manifest `sha256:a340fee9790ca22ebe5830aa01288f7a5247b7f966250efe881bb5288fe0ea3d`
  (local-only; not pushed/tagged).
- Lightweight emulated smoke test passed:
  `docker run --rm --platform linux/amd64 --entrypoint node umba-workflow:phase2-amd64 -e ...`
  printed `platform=linux arch=x64 node=v24.22.1`.
- CI dry-run [`52704905087`](https://github.com/ivonexauce/UMBA-Workflow/actions/runs/52704905087)
  built the `linux/amd64` image, ran the blocking Trivy gate (0 fixable
  HIGH/CRITICAL), and built/verified the multi-arch OCI archive with
  SBOM/provenance for both AMD64 and ARM64.
- **Outstanding:** run the disposable-stack runtime suite (health, sign-in,
  code-step E2E, backup/restore) on a native AMD64 host/staging before public
  release. This is a public-release blocker, not a Phase 1 private-pilot
  blocker for the ARM64 pilot.

## 7. Summary of runtime results

| Test | Result |
|------|--------|
| Compose config validation (all 3 files) | PASS |
| Image scan gate (local ARM64, fresh DB) | PASS — 0 fixable HIGH/CRITICAL |
| Hardening runtime checks (read-only rootfs, tmpfs, caps, no-new-privileges, internal network, limits, non-root) | PASS |
| Code-step E2E in hardened stack | PASS |
| Default stop-mode backup | PASS |
| Full-volume restore + flow execution | PASS |
| `--no-stop` backup (no container restarts) | PASS |
| Restart / down-up persistence | PASS |
| Interactive browser test (landing, redirect, sign-in, flows, builder) | PASS (final run; 6 benign `/platform-billing/info` 404s) |
| Memory-limit tuning stability (app 2G / worker 1G) | PASS |
| AMD64 local Buildx build | PASS (local image built, exit 0) |
| AMD64 emulated Node smoke test | PASS (`process.arch=x64`, Node v24.22.1) |
| AMD64 full-stack runtime E2E | NOT RUN (CI builds/scans AMD64; native AMD64 runtime validation pending) |

## 8. Cleanup and residual state

- Disposable Student containers, networks, and volumes removed; temporary
  override removed.
- Main private-pilot stack and volumes preserved and healthy.
- No credentials, browser profiles, screenshots, or temporary scripts were
  added to git.
- All runtime evidence is in `/tmp/phase2-evidence/` and the temporary tooling
  in `/tmp/p2tools/`; these are not committed and may be discarded.
