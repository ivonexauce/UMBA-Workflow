# Documentation

This folder contains documentation for running and deploying UMBA Workflow.

- [`LOCAL_DEVELOPMENT.md`](./LOCAL_DEVELOPMENT.md) — run the web app locally without Docker
- [`DEPLOYMENT.md`](./DEPLOYMENT.md) — self-host on a Linux VPS (HTTPS, persistent storage, backups, env vars)

## Repository layout

```
packages/web/        # Rebranded web SPA (React + Vite), includes public landing page at /
packages/core/*      # Upstream core packages (shared, utils, formula, etc.)
packages/pieces/framework  # Upstream pieces framework
packages/ee/         # Enterprise embed SDK (fetched at build time, not committed)
deploy/              # Docker Compose, Caddyfile, branded email templates
scripts/             # fetch-embed-sdk.sh, backup.sh
brand/               # Supplied UMBA logo pack (not committed)
```

## Upstream attribution

UMBA Workflow is based on Activepieces open-source software (Community Edition,
v0.95.0, MIT License) by Activepieces Inc. Upstream copyright and attribution
are preserved. See [NOTICE.md](../NOTICE.md).
