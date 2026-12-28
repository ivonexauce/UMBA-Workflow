# Documentation

This folder contains documentation for running and deploying UMBA Workflow.

- [`LOCAL_DEVELOPMENT.md`](./LOCAL_DEVELOPMENT.md) — run the web app locally without Docker
- [`DEPLOYMENT.md`](./DEPLOYMENT.md) — self-host on a Linux VPS (HTTPS, persistent storage, backups, env vars)
- [`STUDENT_INSTALLATION.md`](./STUDENT_INSTALLATION.md) — isolated local Student Edition
- [`PRODUCTION_DEPLOYMENT.md`](./PRODUCTION_DEPLOYMENT.md) — production image/Compose deployment
- [`DOCKER.md`](./DOCKER.md) — image build, runtime and limitations
- [`DOCKER_HUB_RELEASE.md`](./DOCKER_HUB_RELEASE.md) — controlled release workflow
- [`SECURITY.md`](./SECURITY.md) — security review and unresolved limitations
- [`BACKUP_AND_RESTORE.md`](./BACKUP_AND_RESTORE.md) — backup script options and restore procedures
- [`LOCAL_TESTING.md`](./LOCAL_TESTING.md) — local acceptance checklist and known baseline failures

## Repository layout

```
packages/web/        # Rebranded web SPA (React + Vite), includes public landing page at /
packages/core/*      # Upstream core packages (shared, utils, formula, etc.)
packages/pieces/framework  # Upstream pieces framework
packages/ee/         # Enterprise embed SDK (fetched at build time, not committed)
docker-compose*.yml  # Base, Student and Production Compose files
deploy/              # Caddyfile and branded email templates
website/             # Static pre-release portal
scripts/             # fetch-embed-sdk.sh, backup.sh
brand/               # Supplied UMBA logo pack (not committed; website/logo.svg derived)
```

## Upstream attribution

UMBA Workflow is based on Activepieces open-source software (Community Edition,
v0.95.0, MIT License) by Activepieces Inc. Upstream copyright and attribution
are preserved. See [NOTICE.md](../NOTICE.md).
