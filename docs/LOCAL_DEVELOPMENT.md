# Local Development

Run the UMBA Workflow web app locally without Docker, for development and
testing.

## Prerequisites

- [Bun](https://bun.sh/) v1.5.0 (at `~/.bun/bin/bun`)
- Node.js v26 (for the upstream runtime image, not needed for local web dev)
- Git
- ~4 GB free memory

## Setup

```bash
# Add Bun to PATH (adjust for your shell)
export PATH="$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

# Clone the repo (feature branch contains the UMBA rebrand)
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand

# Install dependencies (the Enterprise embed SDK is fetched first)
./scripts/fetch-embed-sdk.sh
bun install
```

## Run the web app (dev mode)

```bash
cd packages/web
export PATH="$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
bun run serve      # Vite dev server, http://localhost:5173 by default
```

Open the dev URL in your browser. The public landing page is at `/`.

## Build the web bundle

```bash
cd packages/web
bun run build      # output → dist/packages/web
```

## Run tests

```bash
cd packages/web
bun run test       # vitest (jsdom)
```

## Typecheck

```bash
cd packages/web
bun run typecheck  # tsc --noEmit (app + spec)
```

Note: the trimmed workspace's `tsc --noEmit -p tsconfig.app.json` reports some
pre-existing module-resolution errors (`@activepieces/core-utils`) that are not
caused by the UMBA rebrand and do not affect the Vite build (Vite resolves
workspace aliases at build time).

## Lint

```bash
cd packages/web
bun run lint       # tailwind class check + eslint
```

## Full stack (app + API + worker + postgres + redis)

Local web dev only serves the frontend. To run the full stack locally, use
Docker Compose (see `docs/DEPLOYMENT.md` and `docker-compose.yml`):

```bash
cp .env.example .env
# Edit .env: set AP_POSTGRES_PASSWORD, AP_ENCRYPTION_KEY, AP_JWT_SECRET
docker compose up -d --build
```

The app binds to `127.0.0.1:8080` by default (`AP_PORT` in `.env`).

## Environment variables for local dev

See `.env.example` for the full list. The minimum set for a local run:

- `AP_ENVIRONMENT=prod` (or `development`)
- `AP_FRONTEND_URL=http://localhost:8080`
- `AP_POSTGRES_HOST=postgres`, `AP_POSTGRES_PORT=5432`
- `AP_POSTGRES_DATABASE`, `AP_POSTGRES_USERNAME`, `AP_POSTGRES_PASSWORD`
- `AP_REDIS_HOST=redis`, `AP_REDIS_PORT=6379`
- `AP_ENCRYPTION_KEY` (32 hex chars: `openssl rand -hex 16`)
- `AP_JWT_SECRET` (`openssl rand -hex 32`)
- `AP_EXECUTION_MODE=UNSANDBOXED`
- `AP_TELEMETRY_ENABLED=false`
