#!/usr/bin/env bash
# Spielt die SQL-Dateien in eine frische lokale Postgres-Datenbank (15+) ein und prüft sie. Nicht als root starten.
#   ./datenbank/test.sh
set -euo pipefail
cd "$(dirname "$0")"
PG_BIN="${PG_BIN:-$(dirname "$(command -v initdb || ls /usr/lib/postgresql/*/bin/initdb | tail -1)")}"
DIR="$(mktemp -d)"
trap '"$PG_BIN/pg_ctl" -D "$DIR/data" stop -m fast >/dev/null 2>&1 || true; rm -rf "$DIR"' EXIT
"$PG_BIN/initdb" -D "$DIR/data" -U postgres -A trust >/dev/null
"$PG_BIN/pg_ctl" -D "$DIR/data" -o "-p 54331 -k $DIR -c listen_addresses=''" -l "$DIR/log" start >/dev/null
run() { "$PG_BIN/psql" -h "$DIR" -p 54331 -U postgres -d postgres -v ON_ERROR_STOP=1 -q -o /dev/null "$@"; }
run -f test/nachbau.sql
for f in [0-9]*.sql; do run -f "$f"; done
run -f test/pruefung.sql 2>&1 | sed -E 's/^psql:[^ ]+ NOTICE:  //'
echo "Alle Prüfungen bestanden."
if command -v node >/dev/null; then PSQL="$PG_BIN/psql" node test/gleich.cjs "$DIR" 54331; fi
