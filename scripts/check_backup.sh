#!/bin/bash
# Prova un ripristino vero: backup del Supabase locale, database azzerato e
# ricostruito dalle sole migrazioni, dati rimessi, e confronto riga per riga.
#
# AZZERA IL DATABASE LOCALE, e alla fine lo lascia com'e' dopo `supabase start`.
# Per questo non sta in verify.sh e chiede una conferma esplicita.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${EM_AZZERA_LOCALE:-0}" != "1" ]; then
  echo "Questa prova azzera il database Supabase locale. Per lanciarla: EM_AZZERA_LOCALE=1 $0" >&2
  exit 1
fi
source "$(dirname "$0")/db_assert.sh"
# Fissato qui: questa prova non deve poter toccare un altro database.
export EM_DATABASE_URL="postgresql://postgres:postgres@127.0.0.1:54322/postgres"

CARTELLA="$(mktemp -d)"
trap 'rm -rf "$CARTELLA"' EXIT
azzera() {
  supabase db reset "$@" > "$CARTELLA/reset.log" 2>&1 || { cat "$CARTELLA/reset.log" >&2; exit 1; }
}

# Un'impronta per tabella, contenuto compreso: il conteggio da solo non vede una
# colonna persa.
impronte() {
  db_query "select format('select %L || md5(coalesce(string_agg(t::text, chr(10) order by t::text), '''')) from %s t;',
                          c.oid::regclass || ' ', c.oid::regclass)
              from pg_class c
             where c.relkind = 'r' and (c.relnamespace = 'public'::regnamespace
                or c.oid in ('auth.users'::regclass, 'auth.identities'::regclass))
             order by c.oid::regclass::text" \
    | docker exec -i "$CONTAINER" psql -qAt -v ON_ERROR_STOP=1 -U postgres -d postgres
}

echo "-- una serata da salvare"
db_query "
begin;
set local \"request.jwt.claims\" = '{\"sub\":\"00000000-0000-4000-8000-0000000000e8\",\"app_metadata\":{\"station_role\":\"cassa\"}}';
do \$\$
declare v_cliente uuid; v_ordine uuid;
begin
  insert into customers (name, contact) values (E'Prova \"backup\"\\ttab\\\\ e a\\ncapo', '333 900 0009') returning id into v_cliente;
  perform verify_pin((select id from staff where name = 'Titolare'), '9999');
  perform submit_order(gen_random_uuid(), (select id from tables where name = '4'), 2, null,
    jsonb_build_array(jsonb_build_object('menu_item_id', (select id from menu_items where name = 'Margherita'), 'quantity', 2)));
  select id into v_ordine from orders where status = 'aperto' order by opened_at desc limit 1;
  perform record_payment(v_ordine, 'contanti', 1600, null, null, null, v_cliente);
end \$\$;
commit;" >/dev/null
impronte > "$CARTELLA/prima"

echo "-- backup"
./scripts/backup.sh "$CARTELLA/copie" 2>"$CARTELLA/avvisi" || { cat "$CARTELLA/avvisi" >&2; exit 1; }
FILE="$(ls "$CARTELLA"/copie/*.sql.gz)"
if ./scripts/ripristina.sh "$FILE" >/dev/null 2>&1; then
  echo "FAIL: il ripristino ha accettato un database con dei dati" >&2; exit 1
fi

echo "-- progetto nuovo, dalle sole migrazioni"
azzera --no-seed
assert 0 "il progetto nuovo e' vuoto" "select count(*) from auth.users"
cp "$FILE" "$CARTELLA/easymanager-x-m00001.sql.gz"
if ./scripts/ripristina.sh "$CARTELLA/easymanager-x-m00001.sql.gz" >/dev/null 2>&1; then
  echo "FAIL: il ripristino ha accettato un backup di un'altra migrazione" >&2; exit 1
fi

echo "-- ripristino"
./scripts/ripristina.sh "$FILE"
impronte > "$CARTELLA/dopo"
diff "$CARTELLA/prima" "$CARTELLA/dopo" || { echo "FAIL: i dati ripristinati non sono quelli salvati" >&2; exit 1; }

# I dati identici non bastano: il locale deve poter ricominciare a lavorare.
assert t "il PIN apre il turno, e il registro continua a numerare" "
begin;
set local \"request.jwt.claims\" = '{\"sub\":\"00000000-0000-4000-8000-0000000000e8\",\"app_metadata\":{\"station_role\":\"cassa\"}}';
select verify_pin((select id from staff where name = 'Titolare'), '9999'); rollback;"
assert_sql_fails_with 42501 "il registro delle azioni e' ancora immutabile" "delete from action_log"
assert 1 "la pulizia dei dati personali e' in programma" \
  "select count(*) from cron.job where jobname = 'pulisci-dati-personali' and active"
CHIAVE="$(supabase status -o env 2>/dev/null | sed -n 's/^ANON_KEY="\(.*\)"$/\1/p')"
CODICE="$(curl -s -o /dev/null -w '%{http_code}' -m 20 --retry 10 --retry-all-errors --retry-delay 2 \
  -X POST "http://127.0.0.1:54321/auth/v1/token?grant_type=password" \
  -H "apikey: $CHIAVE" -H "Content-Type: application/json" \
  -d '{"email":"admin@dev.local","password":"dev-password"}')"
[ "$CODICE" = "200" ] || { echo "FAIL: una postazione non rientra dopo il ripristino (HTTP $CODICE)" >&2; exit 1; }

azzera
echo "BACKUP OK"
