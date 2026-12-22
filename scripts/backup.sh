#!/bin/bash
# Una copia di tutti i dati del locale, fuori da Supabase.
#
#   EM_DATABASE_URL='postgresql://…' ./scripts/backup.sh ~/Backup/EasyManager
#
# Salva i dati (schema `public` e gli accessi delle postazioni), non lo schema:
# quello sta nelle migrazioni, e il nome del file dice a quale fermarsi. Vedi
# docs/produzione/backup-e-ripristino.md.
#
# Il file contiene dati personali e gli accessi: va tenuto su un disco cifrato e
# mai dentro il repository, che e' pubblico.
set -euo pipefail
cd "$(dirname "$0")/.." && RADICE="$PWD" && cd - >/dev/null
CARTELLA="${1:?uso: backup.sh <cartella>}"
source "$RADICE/scripts/pg.sh"

mkdir -p "$CARTELLA"
CARTELLA="$(cd "$CARTELLA" && pwd -P)"
case "$CARTELLA/" in
  "$(cd "$RADICE" && pwd -P)"/*) echo "ERRORE: la cartella e' dentro il repository, che e' pubblico." >&2; exit 1 ;;
esac

umask 077
INIZIO=$SECONDS
MIGRAZIONE="$(ultima_migrazione)"
[ -n "$MIGRAZIONE" ] || { echo "ERRORE: questo database non ha migrazioni." >&2; exit 1; }
FILE="$CARTELLA/easymanager-$(date +%Y%m%d-%H%M%S)-m$MIGRAZIONE.sql.gz"
PARZIALE="$FILE.parziale"
trap 'rm -f "$PARZIALE"' EXIT

pg 'pg_dump "$EM_PG_URL" --data-only --no-owner --no-privileges \
      --schema=public --table="public.*" --table=auth.users --table=auth.identities' \
  | gzip > "$PARZIALE"

# Un file troncato e' peggio di nessun file: ci si accorge il giorno sbagliato.
gzip -t "$PARZIALE"
gzip -dc "$PARZIALE" | tail -5 | grep -q "PostgreSQL database dump complete" \
  || { echo "ERRORE: il backup non e' completo." >&2; exit 1; }
RIGHE="$(gzip -dc "$PARZIALE" | righe_del_dump)"
mv "$PARZIALE" "$FILE"

echo "$FILE"
echo "$RIGHE" | awk -F'|' '{ n += $2 } END { print n " righe in " NR " tabelle" }'
echo "tempo: $((SECONDS - INIZIO)) s, dimensione: $(du -h "$FILE" | cut -f1)"
