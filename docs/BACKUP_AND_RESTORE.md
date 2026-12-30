# Backup and Restore — UMBA Workflow

**Script:** `scripts/backup.sh`  
**Status:** Tested 2026-12-28 and 2026-12-30 in an isolated disposable Student Edition stack (macOS ARM64) with the Phase 2 Compose hardening applied. Verified: default stop-mode backup (stack stops/restarts healthy; valid gzip/tar archives; directory `0700`, files `0600`), full-volume restore into freshly recreated volumes (PostgreSQL 1,860 entries, Redis 5, cache 295; stack healthy; API sign-in; restored flow ran and a test step succeeded with expected output), `--no-stop` backup (containers and `StartedAt` unchanged, healthy, valid archive, SQL dump contains 90 `COPY public.` blocks), and restart/persistence across `compose restart` and `down`/`up -d` without `-v`. See caveats below for live-snapshot consistency and restore warnings.

## Backup

```bash
./scripts/backup.sh
```

By default the script:

1. Stops the app and worker containers.
2. Takes a consistent PostgreSQL `pg_dump` into a gzip archive.
3. Stops PostgreSQL and Redis, then archives the actual named volumes mounted
   at `/var/lib/postgresql/data`, `/data`, and `/usr/src/app/cache`.
4. Restarts the stack with `docker compose up -d`.
5. Removes incomplete archive files if any step fails and uses an `EXIT` trap
   to restart a stopped stack even on failure.
6. Writes archives with mode `0600` inside the backup directory (`0700`).

Archives are written to `backups/` with a timestamp:

- `umba-workflow-<timestamp>.sql.gz` — PostgreSQL database dump
- `umba-workflow-<timestamp>-postgres_data.tar.gz` — PostgreSQL volume
- `umba-workflow-<timestamp>-redis_data.tar.gz` — Redis volume
- `umba-workflow-<timestamp>-cache.tar.gz` — App cache volume

Volume names are discovered from the running Compose containers, so the
script works with the base, production, and Student stacks without hardcoded
volume names.

### Options

```bash
# Target the Student stack (isolated umba_workflow_student_* volumes)
./scripts/backup.sh --compose-file docker-compose.student.yml

# Target the production Compose file
./scripts/backup.sh -f docker-compose.production.yml

# Custom backup directory (created with mode 0700)
UMBA_BACKUP_DIR=/secure/umba-backups ./scripts/backup.sh

# Do not stop services (see consistency warning below)
./scripts/backup.sh --no-stop
```

`--no-stop` keeps services running. The SQL dump is still a consistent
`pg_dump`, but the raw PostgreSQL/Redis volume archives are live filesystem
snapshots and may not be transactionally consistent; prefer the SQL dump for
database restores. Phase 2 verified `--no-stop` in a disposable Student stack
(containers remained running with unchanged IDs/`StartedAt`, health stayed
healthy, archives were valid, and the SQL dump contained the expected table
data blocks).

### Confidentiality

Backups contain the database (including encrypted connection credentials and
configuration) and volume contents. Keep the backup directory private, copy
archives off-server, encrypt them at rest, and restrict access. The script
does not encrypt archives itself.

## Restore — database only

Restore the database dump with the stack running but app/worker stopped.
Use the Compose file that matches the target stack.

Base stack (default `docker-compose.yml`):

```bash
set -a; . ./.env; set +a
docker compose stop app worker
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker compose exec -T postgres psql \
      -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
docker compose start app worker
```

Student stack:

```bash
set -a; . ./.env; set +a
docker compose -f docker-compose.student.yml stop app worker
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker compose -f docker-compose.student.yml exec -T postgres psql \
      -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
docker compose -f docker-compose.student.yml start app worker
```

Production stack: use the same Student commands with
`-f docker-compose.production.yml`.

## Restore — full volume

For a full volume restore (e.g. after moving to a new server), stop all
services first, then extract each archived volume into its actual named
volume. The commands below assume the base/production stack and its volumes;
for Student, replace the `docker compose` calls with
`docker compose -f docker-compose.student.yml`, replace the `-v` volume names
with the Student names, and do not mix Student and main volumes. Full-volume
restore was executed successfully in a disposable Student stack in Phase 2
(2026-12-30), including restart, API sign-in, flow presence, and running a
restored workflow step; always verify on a disposable copy first and **never**
run these destructive commands against the main volumes unless intentionally
restoring them.

```bash
# Show volume names for the running stack before stopping it
docker compose ps -q app \
  | xargs docker inspect --format '{{range .Mounts}}{{.Destination}} -> {{.Name}}{{"\n"}}{{end}}'
# Base/production stack: umba_workflow_postgres_data, umba_workflow_redis_data, umba_workflow_cache
# Student stack: umba_workflow_student_postgres_data, umba_workflow_student_redis_data, umba_workflow_student_cache

docker compose down
docker run --rm -v umba_workflow_postgres_data:/target \
  -v "$(pwd)/backups":/backup:ro alpine \
  sh -c 'find /target -mindepth 1 -delete && tar xzf /backup/umba-workflow-<timestamp>-postgres_data.tar.gz -C /target'
docker run --rm -v umba_workflow_redis_data:/target \
  -v "$(pwd)/backups":/backup:ro alpine \
  sh -c 'find /target -mindepth 1 -delete && tar xzf /backup/umba-workflow-<timestamp>-redis_data.tar.gz -C /target'
docker run --rm -v umba_workflow_cache:/target \
  -v "$(pwd)/backups":/backup:ro alpine \
  sh -c 'find /target -mindepth 1 -delete && tar xzf /backup/umba-workflow-<timestamp>-cache.tar.gz -C /target'
docker compose up -d
```

## Restore into an isolated instance (recommended test)

**Never overwrite an existing production database.** Test restores into an
isolated disposable instance first:

```bash
docker run --rm --name umba-restore-test-pg -e POSTGRES_PASSWORD=restoretest \
  -p 127.0.0.1:55432:5432 -d pgvector/pgvector:0.8.0-pg16
docker exec umba-restore-test-pg psql -U postgres \
  -c "CREATE ROLE umba_workflow LOGIN;" \
  -c "CREATE DATABASE umba_restore_test;"
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker exec -i umba-restore-test-pg psql -U postgres -d umba_restore_test
docker stop umba-restore-test-pg && docker rm umba-restore-test-pg
```

The dump contains `OWNER TO` statements for the configured database role
(`AP_POSTGRES_USERNAME`, default `umba_workflow`); create that role in the
test instance first (or expect non-fatal owner errors). Clean up the test
container even if the restore command fails.

## Rollback

Base/Student source-built stacks can roll back code and rebuild:

```bash
git checkout <previous-commit>
docker compose [ -f <compose-file> ] up -d --build
```

Production image deployments roll back by changing `UMBA_IMAGE` (or the
pinned image tag) back to the previous published version and running
`docker compose -f docker-compose.production.yml up -d`. Named volumes persist
data across rollbacks. Database migrations may be forward-only: take a backup
before upgrades and restore the pre-update database dump if a rollback cannot
be applied safely. See [`PRODUCTION_DEPLOYMENT.md`](PRODUCTION_DEPLOYMENT.md).
