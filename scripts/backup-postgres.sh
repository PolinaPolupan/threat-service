#!/usr/bin/env bash
set -Eeuo pipefail

BACKUP_DIR="${BACKUP_DIR:-$HOME/threat-service-deploy/backups}"
CONTAINER="threat-postgres"
TIMESTAMP="$(date +'%Y%m%d_%H%M%S')"
BACKUP_FILE="$BACKUP_DIR/threat-service-$TIMESTAMP.dump"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
umask 077

docker exec "$CONTAINER" sh -c \
  'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
  > "$BACKUP_FILE"

test -s "$BACKUP_FILE"
docker exec -i "$CONTAINER" pg_restore --list < "$BACKUP_FILE" > /dev/null

find "$BACKUP_DIR" -type f -name 'threat-service-*.dump' -mtime +7 -delete

echo "Backup created and verified: $BACKUP_FILE"
