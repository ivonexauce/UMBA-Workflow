# UMBA Workflow

**UMBA Workflow** is a self-hosted, visual workflow automation platform for
office processes, built by [UMBA Consulting Engineers](https://umbaconsulting.com).

It is a rebrand of the Activepieces Community Edition (v0.95.0, MIT licensed)
with a public landing page, UMBA-branded UI, Docker deployment configuration,
and documentation for self-hosting.

**Official website:** https://workflow.umbaconsulting.com  
**GitHub repository:** https://github.com/ivonexauce/UMBA-Workflow  
**Docker Hub repository:** https://hub.docker.com/r/ivonexauceumba/umba-workflow  
**Working branch:** `feature/umba-workflow-rebrand`

## What this is

- A visual flow builder: add triggers, chain actions, configure each step in a form
- Triggers: forms, webhooks, schedules, manual runs
- Human approval steps (pause a run for a person to approve or reject)
- Tables: structured records built into workflows
- Run history, step inputs/outputs, retry failed steps
- Email (SMTP), HTTP, and built-in Community Edition pieces
- Public landing page at `/` with an illustrative reimbursement workflow example
- Docker image build configuration for AMD64 and ARM64 (local runtime validation so far: ARM64; AMD64 image build/scan is prepared in CI and runtime validation is pending)

## What this is not

- Not a hosted SaaS — you self-host it on your own infrastructure
- Not Activepieces Cloud — Enterprise-only features (SSO, embedded portals,
  platform-managed SMTP) are not enabled in this default Community Edition setup
- The landing page's workflow canvas is an illustrative example, not a live demo
- Docker images are built locally and have not been published to Docker Hub
- Workflow execution is **unsandboxed** (`AP_EXECUTION_MODE=UNSANDBOXED`); use only with a trusted single organization / private pilot. See [`docs/SECURITY.md`](docs/SECURITY.md)

## Repository

https://github.com/ivonexauce/UMBA-Workflow

## Quick start (local Docker Compose)

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env
chmod 600 .env

# Generate secrets and paste them into .env:
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
# Set AP_POSTGRES_PASSWORD in .env

docker compose up -d --build
```

Then open http://localhost:8080. The first account you create becomes the
workspace owner. All four services should report healthy (`docker compose ps`);
the inherited upstream health check exits successfully in worker mode instead
of probing HTTP.

## Docker images

| Image | Status |
|-------|--------|
| `umba-workflow:local` | Built locally from source |
| `ivonexauceumba/umba-workflow:0.1.0` | Not published to Docker Hub |
| `ivonexauceumba/umba-workflow:latest` | Not published |

Build and run locally: `docker compose up -d --build`

## Student Edition (local testing)

```bash
docker compose -f docker-compose.student.yml up -d --build
```

See [`docs/STUDENT_INSTALLATION.md`](docs/STUDENT_INSTALLATION.md).

## Business Edition (VPS production)

> **Pre-release:** `docker-compose.production.yml` defaults to
> `ivonexauceumba/umba-workflow:0.1.0`, which is **not published** to Docker Hub yet.
> For a source-built evaluation deployment:
>
> ```bash
> docker build -t umba-workflow:local .
> UMBA_IMAGE=umba-workflow:local docker compose -f docker-compose.production.yml up -d
> ```
>
> Do not run the base and production Compose stacks at the same time; they share
> the same project and named volumes by design. Student Edition uses isolated
> `umba_workflow_student_*` volumes.

See [`docs/PRODUCTION_DEPLOYMENT.md`](docs/PRODUCTION_DEPLOYMENT.md).

## Documentation

- [`docs/DOCKER.md`](docs/DOCKER.md) — Docker image architecture
- [`docs/DEPLOYMENT.md`](docs/DEPLOYMENT.md) — VPS deployment (HTTPS, backups)
- [`docs/LOCAL_DEVELOPMENT.md`](docs/LOCAL_DEVELOPMENT.md) — Bun-based web dev
- [`docs/STUDENT_INSTALLATION.md`](docs/STUDENT_INSTALLATION.md) — Student install
- [`docs/PRODUCTION_DEPLOYMENT.md`](docs/PRODUCTION_DEPLOYMENT.md) — VPS deploy
- [`docs/DOCKER_HUB_RELEASE.md`](docs/DOCKER_HUB_RELEASE.md) — Release pipeline
- [`docs/SECURITY.md`](docs/SECURITY.md) — Security review
- [`docs/BACKUP_AND_RESTORE.md`](docs/BACKUP_AND_RESTORE.md) — Backup/restore
- [`docs/LOCAL_TESTING.md`](docs/LOCAL_TESTING.md) — Local testing checklist

## License

MIT License. Based on Activepieces open-source software (MIT License).

See [NOTICE.md](NOTICE.md) for full third-party license information.
