# Docker Hub Release — UMBA Workflow

**Repository:** `ivonexauceumba/umba-workflow`
**Status:** Dry-run verified in GitHub Actions (run `52704905087`, 2026-12-30); images not published
**Pipeline:** `.github/workflows/release.yml`

## Release tags

| Tag | Meaning | Status |
|-----|---------|--------|
| `v0.1.0` | First stable release | Dry-run passed — not published |
| `latest` | Latest stable release | Not published (only after a stable `vX.Y.Z` tag) |
| `student` | Student edition image | Not published |
| `beta` | Pre-release testing image (`-beta` / `-rc`) | Not published |

Docker Hub currently reports zero tags for `ivonexauceumba/umba-workflow`.
No images are published unless the corresponding release exists, has passed
the workflow gates, and publication is explicitly approved.

## Pipeline

The GitHub Actions workflow has four jobs (dry-run executed successfully on
2026-12-30):

1. **validate** — triggers on a pushed `v*` tag or manual dispatch with a
   required `tag` input (e.g. `v0.1.0`). Validates tag format
   `vMAJOR.MINOR.PATCH` with optional `-beta`, `-rc`, or `-student`, validates
   platforms (`linux/amd64`, `linux/arm64`), checks out that tag, and computes
   immutable version tags. Manual dispatch defaults `publish=false` (dry run),
   and a dry-run `ref` input is rejected if `publish=true`.
2. **test** — installs Bun 1.5.0 and frozen-lockfile dependencies, fetches the
   non-committed embed SDK, runs the Tailwind class check, four focused web
   test files (37 tests), and the production web build. Full typecheck/ESLint
   are not release gates because the current trimmed-upstream baseline does
   not pass them; see `docs/LOCAL_TESTING.md`.
3. **build-scan** — builds a `linux/amd64` image and runs a **blocking**
   Trivy 0.70.0 vulnerability scan for fixable `HIGH`/`CRITICAL` findings
   (`--exit-code 1`), uploading the SARIF report as an artifact. The Phase 2
   dry-run passed with zero findings.
4. **publish / multi-arch** — runs only after validate, test, and build-scan
   succeed. Builds a multi-arch OCI archive (`linux/amd64`, `linux/arm64`)
   with SPDX SBOM and SLSA provenance attestations, verifies platforms, blobs,
   attestations, and SHA-256 checksums with
   `scripts/verify-oci-artifact.py`, and uploads dry-run verification
   artifacts. In `publish=false` dry-run mode it never logs in to Docker Hub
   and never pushes. In publish mode (`publish=true` plus an existing tag
   matching the checked-out commit and repository secrets), it logs in only
   then and pushes to Docker Hub; stable tags also publish `latest`,
   `-beta`/`-rc` publish `beta`, `-student` publishes `student`, and the exact
   version tag is always published. The path fails closed on any validation or
   verification mismatch.

Phase 2 status (2026-12-30): the dry-run run `52704905087` completed all four
jobs successfully with inputs `tag=v0.1.0`, `publish=false`,
`platforms=linux/amd64,linux/arm64`. The baseline image had 224 fixable
HIGH/CRITICAL findings (7 CRITICAL, 217 HIGH); the final ARM64 local scan and
the CI dry-run AMD64 blocking scan both report 0 fixable HIGH/CRITICAL findings
(gate exit 0). The multi-arch OCI archive was verified with SBOM/provenance
attestations for both platforms and a SHA-256 checksum; no Docker Hub login or
push occurred. See [`reports/PHASE_2_CI_VERIFICATION.md`](../reports/PHASE_2_CI_VERIFICATION.md)
and [`reports/PHASE_2_SECURITY_REMEDIATION.md`](../reports/PHASE_2_SECURITY_REMEDIATION.md).
Publication is still not approved: the publish path has not been exercised,
workflow execution remains unsandboxed, AMD64 runtime validation is
outstanding, and a new independent pre-release audit is required.

## Controlled release procedure

1. Run the workflow via `workflow_dispatch` with `publish: false` for the
   candidate tag and review the test, build, scan, and SBOM/provenance output.
   (Completed for `v0.1.0` on 2026-12-30; rerun after any image or workflow
   change.)
2. Resolve any blocking scan findings and re-run the dry run. (Phase 2 passes
   the blocking gate; rebuild and rescan after base-image or dependency
   changes.)
3. Only after approval, run `workflow_dispatch` with `publish: true` (or push
   the approved tag). Do not publish from local machines. Publication also
   requires a new independent pre-release audit and completion of the
   outstanding public-release blockers.

## Secrets

The pipeline uses GitHub Actions secrets (not hardcoded), only in the publish
job when `publish=true`:

- `DOCKERHUB_USERNAME` — Docker Hub username
- `DOCKERHUB_TOKEN` — Docker Hub access token

Do not request or hardcode Docker Hub credentials.

## Build locally (equivalent)

```bash
docker compose up -d --build
```

## Do not publish

Images are **not** published to Docker Hub. Phase 2 performed dry-run
verification only; build and run locally from source until publication is
explicitly approved and all release gates are green.
