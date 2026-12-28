# Docker Hub Release — UMBA Workflow

**Repository:** `ivonexauceumba/umba-workflow`  
**Status:** Prepared, not published  
**Pipeline:** `.github/workflows/release.yml`

## Release tags

| Tag | Meaning | Status |
|-----|---------|--------|
| `v0.1.0` | First stable release | Prepared — not published |
| `latest` | Latest stable release | Not published (only after `v0.1.0`) |
| `student` | Student edition image | Not published |
| `beta` | Pre-release testing image | Not published |

No tags are published unless the corresponding release exists and has
passed testing.

## Pipeline

The GitHub Actions workflow (prepared, not executed):

1. Runs on approved release tags or manual dispatch
2. Checks out the correct repository revision
3. Runs linting and type checking
4. Runs relevant unit tests
5. Builds AMD64 and ARM64 images
6. Runs container security scans (Trivy)
7. Verifies image metadata and health checks
8. Publishes versioned images only after successful checks
9. Generates build provenance and SBOM where practical
10. Supports immutable version tags
11. Publishes `latest` only for approved stable releases

## Secrets

The pipeline uses GitHub Actions secrets (not hardcoded):

- `DOCKERHUB_USERNAME` — Docker Hub username
- `DOCKERHUB_TOKEN` — Docker Hub access token

Do not request or hardcode Docker Hub credentials.

## Build locally (equivalent)

```bash
docker compose up -d --build
```

## Do not publish

Images are **not** published to Docker Hub during this task. Build and
run locally from source until publication is approved.
