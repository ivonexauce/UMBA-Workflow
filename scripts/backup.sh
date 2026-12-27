#!/usr/bin/env bash
# Backup UMBA Workflow: PostgreSQL dump + named volume archives.
#
# Usage:
#   ./scripts/backup.sh                 # writes umba-workflow-<date>.sql.gz plus one tar.gz per volume
#   ./scripts/backup.sh --no-stop       # do not stop app/worker containers before dump
#
# Restore (see docs/DEPLOYMENT.md for the full walkthrough):
#   # Stop the stack
#   docker compose stop app worker
#   # Restore the database
#   gunzip -c backups/umba-workflow-<date>.sql.gz | docker compose exec -T postgres psql -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE"
#   # Restore volumes (extract each volume tar into a temp container and copy to the volume path)
#   docker run --rm -v umba_workflow_postgres_data:/target -v "$(pwd)/backups":/backup alpine sh -c "rm -rf /target/* && tar xzf /backup/umba-workflow-<date>-postgres_data.tar.gz -C /target"
#   docker compose start app worker
set -euo pipefail

STOP=true
for arg in "$@"; do
  case "$arg" in
    --no-stop) STOP=false ;;
  esac
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="$ROOT/backups"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
BASENAME="umba-workflow-${TIMESTAMP}"

mkdir -p "$BACKUP_DIR"

cd "$ROOT"

# Source env if present
if [ -f .env ]; then
  # shellcheck disable=SC2046
  set -a; . ./.env; set +a
fi

AP_POSTGRES_DATABASE="${AP_POSTGRES_DATABASE:-umba_workflow}"
AP_POSTGRES_USERNAME="${AP_POSTGRES_USERNAME:-umba_workflow}"

echo "=== UMBA Workflow backup ==="
echo "Timestamp: $TIMESTAMP"

if [ "$STOP" = true ]; then
  echo "Stopping app and worker containers..."
  docker compose stop app worker
fi

echo "Dumping PostgreSQL database '$AP_POSTGRES_DATABASE'..."
docker compose exec -T postgres pg_dump -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE" \
  | gzip > "$BACKUP_DIR/${BASENAME}.sql.gz"

echo "Archiving named volumes..."
docker run --rm \
  -v umba_workflow_postgres_data:/source:ro \
  -v "$BACKUP_DIR":/backup \
  alpine tar czf "/backup/${BASENAME}-postgres_data.tar.gz" -C /source .

docker run --rm \
  -v umba_workflow_redis_data:/source:ro \
  -v "$BACKUP_DIR":/backup \
  alpine tar czf "/backup/${BASENAME}-redis_data.tar.gz" -C /source .

docker run --rm \
  -v umba_workflow_cache:/source:ro \
  -v "$BACKUP_DIR":/backup \
  alpine tar czf "/backup/${BASENAME}-cache.tar.gz" -C /source .

if [ "$STOP" = true ]; then
  echo "Starting app and worker containers..."
  docker compose start app worker
fi

echo "=== Backup complete ==="
ls -lh "$BACKUP_DIR/${BASENAME}"*
