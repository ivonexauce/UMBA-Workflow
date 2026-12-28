#!/usr/bin/env bash
# Backup UMBA Workflow: PostgreSQL dump + named volume archives.
#
# Usage:
#   ./scripts/backup.sh
#   ./scripts/backup.sh --no-stop
#   ./scripts/backup.sh --compose-file docker-compose.student.yml
#   COMPOSE_FILE=docker-compose.production.yml ./scripts/backup.sh
#
# Environment overrides:
#   UMBA_BACKUP_DIR=/path/to/backups   (default: ./backups)
#
# By default the script:
#   1. Stops app/worker, then takes a consistent PostgreSQL dump.
#   2. Stops PostgreSQL/Redis and archives the actual named volumes attached
#      to this Compose stack (base, production, or student), then restarts it.
#   3. Restarts the stack even if any step fails (EXIT trap).
#   4. Writes archives with mode 0600 (backups contain credentials and data).
#
# --no-stop keeps services running. The SQL dump is still a consistent
# pg_dump, but the raw PostgreSQL/Redis volume archives are live snapshots and
# may not be transactionally consistent; prefer the SQL dump for restores.
#
# Restore instructions: docs/BACKUP_AND_RESTORE.md
set -euo pipefail
umask 077

STOP=true
COMPOSE_ARGS=()

usage() {
  sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --no-stop)
      STOP=false
      shift
      ;;
    --compose-file|-f)
      if [ "$#" -lt 2 ]; then
        echo "ERROR: $1 requires a file path" >&2
        exit 2
      fi
      COMPOSE_ARGS+=(-f "$2")
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="${UMBA_BACKUP_DIR:-$ROOT/backups}"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
BASENAME="umba-workflow-${TIMESTAMP}"

cd "$ROOT"

if [ -f .env ]; then
  # shellcheck disable=SC2046
  set -a; . ./.env; set +a
fi

AP_POSTGRES_DATABASE="${AP_POSTGRES_DATABASE:-umba_workflow}"
AP_POSTGRES_USERNAME="${AP_POSTGRES_USERNAME:-umba_workflow}"

compose() {
  docker compose ${COMPOSE_ARGS[@]+"${COMPOSE_ARGS[@]}"} "$@"
}

volume_for_destination() {
  local container_id="$1"
  local destination="$2"
  if [ -z "$container_id" ]; then
    echo "ERROR: required container is not running; start the Compose stack first." >&2
    exit 1
  fi
  local name
  name="$(docker inspect --format "{{range .Mounts}}{{if eq .Destination \"${destination}\"}}{{.Name}}{{end}}{{end}}" "$container_id")"
  if [ -z "$name" ]; then
    echo "ERROR: no named volume mounted at ${destination} in container ${container_id}." >&2
    exit 1
  fi
  printf '%s\n' "$name"
}

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

POSTGRES_CID="$(compose ps -q postgres)"
REDIS_CID="$(compose ps -q redis)"
APP_CID="$(compose ps -q app)"
POSTGRES_VOLUME="$(volume_for_destination "$POSTGRES_CID" /var/lib/postgresql/data)"
REDIS_VOLUME="$(volume_for_destination "$REDIS_CID" /data)"
CACHE_VOLUME="$(volume_for_destination "$APP_CID" /usr/src/app/cache)"

STACK_STOPPED=false
cleanup() {
  local status=$?
  trap - EXIT
  if [ "$status" -ne 0 ]; then
    echo "ERROR: backup failed; removing incomplete archive set." >&2
    rm -f \
      "$BACKUP_DIR/${BASENAME}.sql.gz" \
      "$BACKUP_DIR/${BASENAME}.sql.gz.tmp" \
      "$BACKUP_DIR/${BASENAME}"*.tar.gz \
      "$BACKUP_DIR/${BASENAME}"*.tar.gz.tmp 2>/dev/null || true
  fi
  if [ "$STACK_STOPPED" = true ]; then
    echo "Restarting stopped stack services..."
    if ! compose up -d; then
      echo "ERROR: failed to restart the stack automatically. Run 'docker compose up -d' manually." >&2
      if [ "$status" -eq 0 ]; then
        status=1
      fi
    fi
  fi
  exit "$status"
}
trap cleanup EXIT

archive_volume() {
  local volume="$1"
  local label="$2"
  local out="$BACKUP_DIR/${BASENAME}-${label}.tar.gz"
  echo "Archiving ${label} volume (${volume})..."
  docker run --rm -v "${volume}:/source:ro" alpine tar czf - -C /source . > "${out}.tmp"
  chmod 600 "${out}.tmp"
  mv "${out}.tmp" "$out"
}

echo "=== UMBA Workflow backup ==="
echo "Timestamp: $TIMESTAMP"
echo "Backup directory: $BACKUP_DIR"
echo "Volumes: postgres=${POSTGRES_VOLUME}, redis=${REDIS_VOLUME}, cache=${CACHE_VOLUME}"

if [ "$STOP" = true ]; then
  # Mark stopped before stopping anything so the EXIT trap restarts the stack
  # even if a stop command fails part-way through.
  STACK_STOPPED=true
  echo "Stopping app and worker containers..."
  compose stop app worker
fi

echo "Dumping PostgreSQL database '$AP_POSTGRES_DATABASE'..."
SQL_TMP="$BACKUP_DIR/${BASENAME}.sql.gz.tmp"
compose exec -T postgres pg_dump -U "$AP_POSTGRES_USERNAME" -d "$AP_POSTGRES_DATABASE" \
  | gzip -c > "$SQL_TMP"
chmod 600 "$SQL_TMP"
mv "$SQL_TMP" "$BACKUP_DIR/${BASENAME}.sql.gz"

if [ "$STOP" = true ]; then
  echo "Stopping PostgreSQL and Redis for consistent volume archives..."
  compose stop postgres redis
fi

archive_volume "$POSTGRES_VOLUME" "postgres_data"
archive_volume "$REDIS_VOLUME" "redis_data"
archive_volume "$CACHE_VOLUME" "cache"

if [ "$STOP" = true ]; then
  echo "Restarting stack..."
  compose up -d
  STACK_STOPPED=false
fi

echo "=== Backup complete ==="
ls -lh "$BACKUP_DIR/${BASENAME}"*
