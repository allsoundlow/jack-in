#!/usr/bin/env bash
# Local DB helper.
#   scripts/db.sh init         (re)create role + db + schema + seed. Wipes data.
#   scripts/db.sh drop         remove db + role
#   scripts/db.sh psql [args]  connect to app db as app user (extra args go to psql).
#                              Uses db/psqlrc: your ~/.psqlrc + ON_ERROR_ROLLBACK off.
#   scripts/db.sh run <file> [args]
#                              run a .sql file as app user and exit (no interactive session).
#                              Echoes each statement; stops at first error.
set -euo pipefail

# Absolute path to db/, so it works from any cwd without cd-ing
# (psql keeps your cwd, so relative paths like \i q1.sql resolve where you are).
DB_DIR="$(cd "$(dirname "$0")/../db" && pwd)"

DATABASE_URL="${DATABASE_URL:-postgres://ticketmaster:ticketmaster@localhost:5432/ticketmaster}"

case "${1:-}" in
  init) psql -X -d postgres -f "$DB_DIR/init.sql" ;;
  drop) psql -X -d postgres -f "$DB_DIR/drop.sql" ;;
  psql) shift; PSQLRC="$DB_DIR/psqlrc" exec psql "$DATABASE_URL" "$@" ;;
  run)
    [ -n "${2:-}" ] || { echo "usage: $0 run <file.sql> [psql args]" >&2; exit 1; }
    file="$2"; shift 2
    exec psql -X -v ON_ERROR_STOP=1 -e "$DATABASE_URL" -f "$file" "$@"
    ;;
  *)
    echo "usage: $0 <init|drop|psql|run>" >&2
    exit 1
    ;;
esac
