# Phase 2 Security Remediation — UMBA Workflow

**Date:** 2026-12-30  
**Branch:** `feature/umba-workflow-rebrand`  
**Phase 1 decision (unchanged):** `APPROVED FOR PRIVATE PILOT` (ARM64 only)  
**Public release decision:** NOT APPROVED — a new independent pre-release audit is required.

## 1. Scope and constraints

Phase 2 addressed the security remediation items carried from the Phase 1
independent audit (`reports/INDEPENDENT_PRE_RELEASE_AUDIT.md`):

- Fix fixable `HIGH`/`CRITICAL` findings in the UMBA Workflow image while
  keeping the blocking Trivy gate (`--severity HIGH,CRITICAL --ignore-unfixed
  --exit-code 1`).
- Harden the three repository Compose stacks without changing `.env`
  handling, host ports, named volumes, or backup/restore compatibility.
- Verify the release workflow in dry-run mode only: **no images published, no
  Docker Hub login on dry-run, no tags created, no deployment, no DNS or
  Cloudflare changes, no public exposure**.
- Work only on `feature/umba-workflow-rebrand`; `main` was not modified.
- Use disposable stacks/volumes for runtime tests; preserve the existing
  private-pilot stack and its volumes.

`main` local and remote remained at
`0596052fb6c0d0d8de06d6932a39b38e1c109631`. No git tags and no Docker Hub tags
were created or pushed.

## 2. Commits and changed files

| Commit | Purpose |
|--------|---------|
| `709a2751f73aa9cbbffcbb0e928cb1ca9cf79b53` | Phase 2: remediate image vulnerabilities, harden Compose, and verify release dry run artifacts |
| `a35125719544ddfe43aea83d26b5033e7b28885b` | Build web bundle on build platform for multi-arch image builds |
| Final Phase 2 documentation commit | Documentation, website, and Phase 2 reports (this file) |

Files changed by the implementation commits (`30ba9be..a351257`):

| File | Change |
|------|--------|
| `Dockerfile` | OS upgrade, vulnerable global/runtime dependency remediation, build-platform web build |
| `scripts/patch-runtime-dependencies.sh` | New deterministic, hash-verified runtime dependency patcher and verifier (638 lines) |
| `docker-compose.yml` | Read-only rootfs, tmpfs, capability drop, `no-new-privileges`, internal backend network, resource limits |
| `docker-compose.production.yml` | Same hardening, preserving image/volume/project compatibility |
| `docker-compose.student.yml` | Same hardening, preserving isolated Student project/volumes/port |
| `.github/workflows/release.yml` | Dry-run safety (`ref` only with `publish=false`), tag/commit checks, multi-arch OCI archive, SBOM/provenance/checksum verification, fail-closed publish gating |
| `scripts/verify-oci-artifact.py` | New OCI archive/SBOM/provenance/checksum verifier (375 lines) |

The final commit additionally updates `docs/`, `website/`, `README.md`, and
adds the four Phase 2 reports; the final assistant response records that
commit hash.

## 3. Vulnerability baseline and final scan

Tool: Trivy `0.70.0`, image scan (`--scanners vuln`), `--severity HIGH,CRITICAL
--ignore-unfixed`, fresh vulnerability database downloaded 2026-12-30.

| Image | CRITICAL | HIGH | Total fixable HIGH/CRITICAL | Gate exit |
|-------|----------|------|----------------------------|-----------|
| Baseline runtime (pre-Phase 2) | 7 | 217 | **224** | would fail |
| Phase 2 ARM64 image (`umba-workflow:phase2-test`) | 0 | 0 | **0** | **0 (pass)** |
| CI dry-run AMD64 image | 0 | 0 | **0** | **0 (pass)** |

Baseline details (reconstructed by rescanning the pre-Phase 2 runtime image
with the same gate flags and fresh DB):

- 224 findings across 146 unique advisory IDs: 68 OS package findings
  (`os-pkgs`) and 156 language package findings (`lang-pkgs`).
- Largest contributors by package: `linux-libc-dev` (45), `tar`
  (`6.2.1`/`7.5.9`/`7.5.24`, 48 findings combined), Go `stdlib` (multiple
  embedded binaries), `libexpat1` (5), `engine.io` (2), `simple-git` (2).
- Critical advisory IDs observed: `CVE-2025-68121` (Go `stdlib`),
  `CVE-2026-102828` (`simple-git`), `CVE-2026-102829`
  (`@simple-git/argv-parser`), `CVE-2026-25896` (`fast-xml-parser`), and
  `CVE-2026-59873` (`tar`, multiple installed copies).

The final ARM64 scan produced no vulnerability entries at all (`json`
`Results` had zero `HIGH`/`CRITICAL` vulnerabilities) and the table gate
exited 0. The CI dry-run AMD64 job ran the same blocking gate and succeeded;
see [`PHASE_2_CI_VERIFICATION.md`](PHASE_2_CI_VERIFICATION.md).

## 4. Remediation applied

### 4.1 Docker image (`Dockerfile` + `scripts/patch-runtime-dependencies.sh`)

1. **OS packages:** `apt-get update && apt-get upgrade -y --no-install-recommends`
   updates Debian 12 packages in the pinned upstream base image.
2. **Global tooling:** removes the upstream global `esbuild` in its own layer
   (hiding the vulnerable binary with an overlay whiteout), then installs
   `npm@12.2.3` and `esbuild@0.28.2` globally with cache cleanup.
3. **Runtime dependency patch script** (runs as root during build, verifies
   every original patched file hash before and after, downloads exact
   integrity-pinned npm tarballs, executes no lifecycle scripts, and fails the
   build on any mismatch):
   - Replaces in the upstream Bun isolated store: `simple-git@3.36.0` →
     `4.3.0`, `@simple-git/argv-parser@1.1.1` → `3.1.3`, `axios@1.20.0` →
     `1.21.0`, `mammoth@1.11.0` → `1.12.3`, `tar@6.2.1` and `tar@7.5.24` →
     `tar@8.2.3`.
   - Patches npm's bundled `tar` 7.x call sites for `tar@8.2.3` across seven
     files (`npm` tar util, stage download, pacote dir/fetcher, libnpmdiff
     tarball/untar, npm's node-gyp install) and patches the Bun-store
     `node-gyp@8.4.1` `tar` call site.
   - Re-points Bun-store symlinks to fixed copies already present upstream:
     `@fastify/static@8.3.0` → `10.1.2`, `engine.io@6.5.5` → `6.6.13`,
     `fast-xml-parser@5.2.5` → `5.12.1`, `ws@8.17.1`/`8.21.3` → `8.23.2`,
     `esbuild@0.25.0` → `0.28.1`, and the matching
     `@esbuild/linux-{arm64,x64}@0.25.0` → `0.28.1`; deletes the old
     vulnerable store entries.
   - Runs `node --check` on all patched files, verifies patched package
     versions and module loading (`axios`, `simple-git`, `mammoth`,
     `@fastify/static`, `fast-xml-parser`, `engine.io`/`ws`, `esbuild`
     transform smoke test, `tar.extract` availability for `node-gyp`,
     `sqlite3`, `redis-memory-server`), verifies npm's bundled `tar` is
     `8.2.3`, and runs offline `npm pack`/`npm publish --dry-run`/`npm install`
     smoke tests.
4. **Multi-arch build fix:** the static web bundle stage is pinned to
   `$BUILDPLATFORM` (`a351257`) so multi-arch ARM64 builds do not run
   Bun/Angular under QEMU; only the runtime stage is target-specific.

The runtime entrypoint, non-root `node` user (uid 1000), cache directory
ownership, upstream health check, and APP/WORKER selection are unchanged.

### 4.2 Compose hardening (`docker-compose*.yml`)

All three Compose files now include:

- `read_only: true` on app, worker, postgres, redis.
- Bounded `/tmp` tmpfs: 256 MB for app/postgres/redis, 512 MB for worker.
- `cap_drop: [ALL]`; PostgreSQL and Redis add back only `CHOWN`,
  `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID`.
- `security_opt: ["no-new-privileges:true"]`.
- Internal `backend` network for app/worker/postgres/redis; only the app is
  published, on `127.0.0.1:${AP_PORT:-8080}`.
- `deploy.resources.limits` for CPUs/memory/pids on all services. Final
  memory limits after runtime tuning: app `2G`, worker `1G`, postgres `1024M`,
  redis `512M`. The app limit was raised from `1536M` to `2G` because Node's
  cgroup-derived V8 heap cap at 1.5G (`864 MB`) caused a fatal heap OOM during
  startup/piece-catalog seeding under load; worker was set to `1G`.
- Existing `.env`, port mappings, named volumes, health checks, and
  APP/WORKER mode settings preserved.

Validation: `docker compose -f <file> config -q` passed for all three files.
A disposable hardened stack was launched and verified for read-only rootfs,
writable tmpfs/cache behavior, dropped capabilities, `no-new-privileges`,
resource limits, internal network, non-root users, and a successful code-step
E2E run; see [`PHASE_2_RUNTIME_TESTS.md`](PHASE_2_RUNTIME_TESTS.md).

### 4.3 Release pipeline hardening (`.github/workflows/release.yml`)

- Dry-run `ref` input is rejected when `publish=true`.
- Publish requires the release tag to exist and match the checked-out commit.
- `publish=false` never logs into Docker Hub and never pushes.
- Multi-arch builds produce an OCI archive; the workflow verifies platforms,
  SBOM attestations, SLSA provenance, and checksums with
  `scripts/verify-oci-artifact.py`, uploads dry-run verification artifacts, and
  fails closed on any mismatch.
- Docker Hub login/push remains gated behind `publish=true` and repository
  secrets; none were requested, printed, or used.
- Workflow syntax validated with actionlint 1.7.7, all `run` blocks with
  `bash -n`, YAML parsing checked, and verifier tested with positive and
  negative OCI fixtures. Full CI evidence is in
  [`PHASE_2_CI_VERIFICATION.md`](PHASE_2_CI_VERIFICATION.md).

## 5. Tests, evidence, and limitations

| Check | Result |
|-------|--------|
| Baseline Trivy gate on pre-Phase 2 image | 224 fixable HIGH/CRITICAL (7 CRITICAL, 217 HIGH) — failed as expected |
| Local ARM64 Trivy gate on `umba-workflow:phase2-test` (fresh DB) | **Pass** — 0 fixable HIGH/CRITICAL, exit 0 |
| CI dry-run AMD64 blocking Trivy gate | **Pass** (see CI report) |
| Runtime dependency verification during build | **Pass** (npm smoke tests, module loads, esbuild transform, tar checks) |
| Compose config validation (3 files) | **Pass** |
| Hardened disposable stack runtime checks + code-step E2E | **Pass** |
| Default stop-mode backup / full-volume restore / `--no-stop` backup | **Pass** (see [`PHASE_2_RUNTIME_TESTS.md`](PHASE_2_RUNTIME_TESTS.md)) |
| Restart and down/up persistence (without `-v`) | **Pass** (see [`PHASE_2_RUNTIME_TESTS.md`](PHASE_2_RUNTIME_TESTS.md)) |
| Interactive browser test (landing, auth redirect, sign-in, flows, builder) | **Pass** on final run; 6 benign `/api/v1/platform-billing/info` 404s (see [`PHASE_2_RUNTIME_TESTS.md`](PHASE_2_RUNTIME_TESTS.md)) |
| GitHub Actions dry-run | See [`PHASE_2_CI_VERIFICATION.md`](PHASE_2_CI_VERIFICATION.md) |
| Docker Hub publication | **Not performed** — zero tags |

Reproduce the scan:

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro \
  aquasec/trivy:0.70.0 image --scanners vuln --timeout 20m \
  --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 \
  umba-workflow:phase2-test
```

### Residual risks and limitations

- **Gate scope:** the gate covers fixable `HIGH`/`CRITICAL` findings only.
  Unfixed advisories and `MEDIUM`/`LOW` findings are not claimed clean and were
  not enumerated as a release gate; rescan regularly. Rebuild and rescan on
  every upstream base-image update.
- **Overlay remediation fragility:** the fix patches pinned upstream runtime
  artifacts rather than upgrading Activepieces or its dependency lockfile.
  Script hash checks fail closed if upstream content changes, but patch scope
  is specific to `activepieces:0.95.0` + Debian 12.15 and must be revalidated
  for any base-change.
- **Unfixed/ignored advisories:** `--ignore-unfixed` intentionally excludes
  vulnerabilities with no available fix; they remain present.
- **Unsandboxed execution remains CRITICAL:** Phase 2 does not sandbox workflow
  code. `AP_EXECUTION_MODE=UNSANDBOXED` still gives workflow code worker
  environment/network/cache access. Public/multi-tenant use is blocked.
- **Compose hardening is deployment-enforced:** an operator bypassing the
  repository Compose files loses read-only rootfs, capability drops,
  `no-new-privileges`, network segmentation, and limits.
- **AMD64 runtime not executed locally:** CI builds and scans AMD64 and builds
  the multi-arch OCI archive, and a local AMD64 Buildx build plus emulated
  Node x64 smoke test succeeded, but full-stack runtime E2E is ARM64-only on
  the 8 GB host (tight memory/disk). Native AMD64 runtime validation is
  required before public release.
- **No human security review:** the sandbox architecture document received an
  independent AI-agent review only; a human/independent security review and
  penetration test are still required.
- **New independent pre-release audit required:** Phase 2 clears the image
  scan and CI dry-run blockers, but public release remains NOT APPROVED until
  a new independent audit reviews all Phase 2 changes and remaining blockers
  (sandboxing, AMD64 runtime, release approval, documentation claims).

## 6. Remaining blockers to public release

1. Workflow execution remains unsandboxed; sandbox architecture + threat model
   are design-only (`reports/WORKFLOW_SANDBOX_ARCHITECTURE.md`).
2. No sandbox implementation or acceptance/red-team test execution.
3. AMD64 runtime E2E not executed locally.
4. Publish path (`publish=true`) has not been executed or approved; Docker Hub
   publication remains gated and zero tags exist.
5. New independent pre-release audit has not been performed after Phase 2.
6. Human/independent security review and penetration test of sandbox, proxy,
   broker, and tenant boundaries are outstanding.
