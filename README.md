# UMBA Workflow

**UMBA Workflow** is a self-hosted, visual workflow automation platform for
office processes, built by [UMBA Consulting Engineers](https://umbaconsulting.com).

It is a rebrand of the Activepieces Community Edition (v0.95.0, MIT licensed)
with a public landing page, UMBA-branded UI, Docker deployment configuration,
and documentation for self-hosting.

## What this is

- A visual flow builder: add triggers, chain actions, configure each step in a form
- Triggers: forms, webhooks, schedules, manual runs
- Human approval steps (pause a run for a person to approve or reject)
- Tables: structured records built into workflows
- Run history, step inputs/outputs, retry failed steps
- Email (SMTP), HTTP, and built-in Community Edition pieces
- Public landing page at `/` with an illustrative reimbursement workflow example

## What this is not

- Not a hosted SaaS — you self-host it on your own infrastructure
- Not Activepieces Cloud — Enterprise-only features (SSO, embedded portals,
  platform-managed SMTP) are not enabled in this default Community Edition setup
- The landing page's workflow canvas is an illustrative example, not a live demo

## Repository

https://github.com/ivonexauce/UMBA-Workflow

## Quick start (local Docker Compose)

```bash
git clone https://github.com/ivonexauce/UMBA-Workflow.git
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env

# Generate secrets and paste them into .env:
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET
# Set AP_POSTGRES_PASSWORD in .env

docker compose up -d --build
```

Then open http://localhost:8080. The first account you create becomes the
workspace owner.

## Documentation

- `docs/LOCAL_DEVELOPMENT.md` — run the web app locally without Docker
- `docs/DEPLOYMENT.md` — self-host on a Linux VPS (HTTPS, persistent storage,
  backups, required env vars)

## License

MIT License. Based on Activepieces open-source software (MIT License).

See [NOTICE.md](NOTICE.md) for full third-party license information.
