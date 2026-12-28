# Backup and Restore — UMBA Workflow

**Script:** `scripts/backup.sh`  
**Status:** Tested locally

## Backup

```bash
./scripts/backup.sh
```

This stops the app/worker, dumps the PostgreSQL database, archives the
named volumes, and restarts the stack. Archives are written to `backups/`
with a timestamp:

- `umba-workflow-<timestamp>.sql.gz` — PostgreSQL database dump
- `umba-workflow-<timestamp>-postgres_data.tar.gz` — PostgreSQL volume
- `umba-workflow-<timestamp>-redis_data.tar.gz` — Redis volume
- `umba-workflow-<timestamp>-cache.tar.gz` — App cache volume

Use `--no-stop` to skip stopping app/worker before the dump.

Copy archives off the server and test restores periodically.

## Restore — database only

Restore the database dump with the stack running but app/worker stopped:

```bash
set -a; . ./.env; set +a
docker compose stop app worker
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker compose exec -T postgres psql \
      -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
docker compose start app worker
```

## Restore — full volume

For a full volume restore (e.g. after moving to a new server):

```bash
docker compose down
docker run --rm -v umba_workflow_postgres_data:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-postgres_data.tar.gz -C /target'
docker run --rm -v umba_workflow_redis_data:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-redis_data.tar.gz -C /target'
docker run --rm -v umba_workflow_cache:/target \
  -v "$(pwd)/backups":/backup alpine \
  sh -c 'rm -rf /target/* && tar xzf /backup/umba-workflow-<timestamp>-cache.tar.gz -C /target'
docker compose up -d
```

## Restore into an isolated instance (recommended test)

Never overwrite an existing production database. Test restores into an
isolated instance first:

```bash
docker run --rm --name umba-restore-test-pg -e POSTGRES_PASSWORD=restoretest \
  -p 127.0.0.1:55432:5432 -d pgvector/pgvector:0.8.0-pg16
docker exec umba-restore-test-pg psql -U postgres -c "CREATE DATABASE umba_restore_test;"
gunzip -c backups/umba-workflow-<timestamp>.sql.gz \
  | docker exec -i umba-restore-test-pg psql -U postgres -d umba_restore_test
docker stop umba-restore-test-pg && docker rm umba-restore-test-pg
```

## Rollback

```bash
git checkout <previous-commit>
docker compose up -d --build
```

Named volumes persist data across rollbacks.
