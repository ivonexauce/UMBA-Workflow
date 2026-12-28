# Docker Hub Release — UMBA Workflow

**Repository:** `ivonexauceumba/umba-workflow`
**Status:** Prepared, not published; pipeline not executed
**Pipeline:** `.github/workflows/release.yml`

## Release tags

| Tag | Meaning | Status |
|-----|---------|--------|
| `v0.1.0` | First stable release | Prepared — not published |
| `latest` | Latest stable release | Not published (only after a stable `vX.Y.Z` tag) |
| `student` | Student edition image | Not published |
| `beta` | Pre-release testing image (`-beta` / `-rc`) | Not published |

Docker Hub currently reports zero tags for `ivonexauceumba/umba-workflow`.
No images are published unless the corresponding release exists, has passed
the workflow gates, and publication is explicitly approved.

## Pipeline

The GitHub Actions workflow (prepared, not executed) has four jobs:

1. **validate** — triggers on a pushed `v*` tag or manual dispatch with a
   required `tag` input (e.g. `v0.1.0`). Validates tag format
   `vMAJOR.MINOR.PATCH` with optional `-beta`, `-rc`, or `-student`, validates
   platforms (`linux/amd64`, `linux/arm64`), checks out that tag, and computes
   immutable version tags. Manual dispatch defaults `publish=false` (dry run).
2. **test** — installs Bun 1.5.0 and frozen-lockfile dependencies, fetches the
   non-committed embed SDK, runs the Tailwind class check, four focused web
   test files (37 tests), and the production web build. Full typecheck/ESLint
   are not release gates because the current trimmed-upstream baseline does
   not pass them; see `docs/LOCAL_TESTING.md`.
3. **build-scan** — builds a `linux/amd64` image and runs a **blocking**
   Trivy 0.70.0 vulnerability scan for fixable `HIGH`/`CRITICAL` findings
   (`--exit-code 1`), uploading the SARIF report as an artifact.
4. **publish** — runs only after validate, test, and build-scan succeed.
   Builds multi-arch images; pushes to Docker Hub only when the validated
   `publish` output is `true` (a tag push or explicit `publish=true` manual
   dispatch). Logs in only in publish mode and uses the
   `DOCKERHUB_USERNAME`/`DOCKERHUB_TOKEN` repository secrets. Stable tags also
   publish `latest`; `-beta`/`-rc` publish `beta`; `-student` publishes
   `student`; the exact version tag is always published. Requests build
   provenance and SBOM attestations when publishing. Manual dispatch with
   `publish=false` builds the multi-arch image without pushing.

Current state caveat: at audit time (2026-12-28) a local Trivy 0.70.0 scan of
the built image (fixable `HIGH`/`CRITICAL` only) reported 7 CRITICAL and
217 HIGH advisories in the pinned upstream base image and bundled
dependencies, so the blocking scan will fail and publication is not ready
until those are addressed. This was verified in the pre-release audit.

## Controlled release procedure

1. Run the workflow via `workflow_dispatch` with `publish: false` for the
   candidate tag and review the test, build, scan, and SBOM/provenance output.
2. Resolve any blocking scan findings and re-run the dry run.
3. Only after approval, run `workflow_dispatch` with `publish: true` (or push
   the approved tag). Do not publish from local machines.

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

Images are **not** published to Docker Hub by this audit. Build and run
locally from source until publication is explicitly approved and all release
gates are green.
