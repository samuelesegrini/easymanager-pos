#!/bin/bash
# Rimette i dati di un backup in un progetto Supabase nuovo.
#
#   EM_DATABASE_URL='postgresql://…' ./scripts/ripristina.sh <file.sql.gz>
#
# Il progetto deve essere vuoto e fermo alla migrazione scritta nel nome del
# file: lo script lo controlla e si rifiuta. Non sovrascrive mai dati: per
# tornare indietro su un progetto in uso se ne crea uno nuovo. Vedi
# docs/produzione/backup-e-ripristino.md.
set -euo pipefail
cd "$(dirname "$0")/.." && RADICE="$PWD" && cd - >/dev/null
FILE="${1:?uso: ripristina.sh <file.sql.gz>}"
source "$RADICE/scripts/pg.sh"

INIZIO=$SECONDS
gzip -t "$FILE"
ATTESA="$(basename "$FILE" | sed -n 's/.*-m\([0-9]*\)\.sql\.gz$/\1/p')"
TROVATA="$(ultima_migrazione)"
if [ -z "$ATTESA" ] || [ "$ATTESA" != "$TROVATA" ]; then
  echo "ERRORE: il backup e' della migrazione '${ATTESA:-?}', il database e' alla '${TROVATA:-nessuna}'." >&2
  exit 1
fi
PIENO="$(pg_query "select (select count(*) from auth.users) + (select count(*) from public.staff)
  + (select count(*) from public.orders) + (select count(*) from public.customers)")"
if [ "$PIENO" != "0" ]; then
  echo "ERRORE: questo database contiene gia' dei dati. Il ripristino va fatto su un progetto vuoto." >&2
  exit 1
fi

ATTESE="$(gzip -dc "$FILE" | righe_del_dump)"
TABELLE="$(echo "$ATTESE" | cut -d'|' -f1 | grep '^public\.' | paste -sd, -)"

# Una transazione sola: o c'e' tutto, o il progetto resta vuoto.
#
# `replica` spegne i trigger e i controlli delle chiavi esterne mentre si
# carica: i punti, i prezzi congelati e il registro sono gia' nei dati, e i
# trigger li conterebbero una seconda volta. Le righe messe dalle migrazioni
# (impostazioni, listini) lasciano il posto a quelle del backup.
{
  echo "begin; set local session_replication_role = replica;"
  echo "truncate $TABELLE;"
  gzip -dc "$FILE"
  echo "commit;"
} | pg 'psql "$EM_PG_URL" -X -q -v ON_ERROR_STOP=1' >/dev/null

CONTA="$(echo "$ATTESE" | cut -d'|' -f1 \
  | sed "s/.*/select '&|' || count(*) from &;/")"
if [ "$(pg_query "$CONTA" | LC_ALL=C sort)" != "$ATTESE" ]; then
  echo "ERRORE: le righe caricate non sono quelle del backup. Non usare questo progetto." >&2
  exit 1
fi
echo "$ATTESE" | awk -F'|' '{ n += $2 } END { print n " righe in " NR " tabelle, tutte presenti" }'
echo "tempo: $((SECONDS - INIZIO)) s"
