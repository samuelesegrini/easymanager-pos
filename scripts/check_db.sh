#!/bin/bash
set -euo pipefail

# psql is not installed on this machine, so we can't connect directly to
# DB_URL like the brief's original script does. Instead, run every query
# through the Postgres container that `supabase start` launches.
#
# Il nome è ancorato al progetto: un filtro per sottostringa (name=supabase_db)
# pescherebbe un container a caso se gira anche un altro progetto Supabase.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione. Lancia 'supabase start' dalla root del progetto." >&2
  echo "       (altro progetto? override con SUPABASE_DB_CONTAINER=<nome> $0)" >&2
  exit 1
fi

db_query() {
  docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"
}

# Fallisce lo script sul primo valore inatteso, dicendo quale asserzione.
assert() {
  local expected="$1" label="$2" sql="$3"
  local actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2
    exit 1
  fi
}

# --- dati: migration + seed applicati ---------------------------------------
assert 4 "stations seeded"    "select count(*) from stations"
assert 3 "staff seeded"       "select count(*) from staff"
assert 6 "menu_items seeded"  "select count(*) from menu_items"
assert 4 "devices seeded"     "select count(*) from devices"
assert 1 "un solo registratore fiscale attivo" \
  "select count(*) from devices where kind='fiscal_register' and active"

# --- verify_pin: crypt() risolvibile dopo il ritorno di pgcrypto in extensions
assert t "verify_pin PIN corretto" "select verify_pin(id, '1111') from staff where name='Mario'"
assert f "verify_pin PIN errato"   "select verify_pin(id, '0000') from staff where name='Mario'"

# --- invarianti di sicurezza ------------------------------------------------
# Girano come postgres (superuser-ish: bypassa RLS e possiede le tabelle),
# quindi non provano l'accesso: interrogano il catalogo, che è ciò che conta.
assert f "anon NON esegue verify_pin" \
  "select has_function_privilege('anon','verify_pin(uuid,text)','execute')"
assert f "anon NON esegue set_sold_out" \
  "select has_function_privilege('anon','set_sold_out(uuid,boolean)','execute')"
assert f "authenticated NON legge staff.pin_hash" \
  "select has_column_privilege('authenticated','staff','pin_hash','select')"
assert 2 "rooms seeded" "select count(*) from rooms"
assert 6 "tables seeded" "select count(*) from tables"
assert 0 "tavoli inizialmente liberi" \
  "select count(*) from table_status where occupied"
assert 10 "RLS attiva su tutte le tabelle applicative" \
  "select count(*) from pg_class
     where relnamespace='public'::regnamespace and relrowsecurity
       and relname in ('stations','staff','menu_categories','menu_items','devices',
                       'rooms','tables','orders','order_submissions','order_lines')"
assert t "table_status usa i privilegi del chiamante" \
  "select coalesce(reloptions @> array['security_invoker=true'], false)
     from pg_class where oid='public.table_status'::regclass"
assert f "authenticated NON modifica il prezzo congelato" \
  "select has_column_privilege('authenticated','order_lines','unit_price_cents','update')"
assert t "authenticated modifica lo stato riga" \
  "select has_column_privilege('authenticated','order_lines','status','update')"
assert f "PUBLIC NON esegue open_order" \
  "select has_function_privilege('public','open_order(uuid,int,uuid)','execute')"
assert f "PUBLIC NON esegue submit_order" \
  "select has_function_privilege(
     'public','submit_order(uuid,uuid,int,uuid,jsonb)','execute')"

assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then
    echo "FAIL: $label" >&2
    exit 1
  fi
}

assert_sql_succeeds "snapshot prezzo e varianti validato dal DB" "
begin;
do \$\$
declare
  v_order uuid;
  v_submission uuid := gen_random_uuid();
  v_item uuid;
  v_line uuid;
  v_base int;
  v_snapshot int;
begin
  select id, price_cents into v_item, v_base
    from menu_items where name='Margherita';
  insert into orders (table_id, covers)
    select id, 2 from tables where name='1'
    returning id into v_order;
  insert into order_submissions (id, order_id) values (v_submission, v_order);
  insert into order_lines
    (submission_id, order_id, menu_item_id, quantity, variants)
    values (v_submission, v_order, v_item, 1,
            '[{\"name\":\"Bufala\",\"price_delta_cents\":250}]'::jsonb)
    returning id, unit_price_cents into v_line, v_snapshot;
  if v_snapshot <> v_base + 250 then
    raise exception 'prezzo variante non calcolato dal DB';
  end if;
  update menu_items set price_cents = price_cents + 100 where id = v_item;
  if (select unit_price_cents from order_lines where id=v_line) <> v_snapshot then
    raise exception 'prezzo storico modificato insieme al menu';
  end if;
end
\$\$;
rollback;"

# --- Review trasversale: la superficie esposta ad `anon` ---
# In Postgres una funzione nasce con EXECUTE a PUBLIC: la sola `grant ... to
# authenticated` NON restringe niente. Serve la revoca esplicita, e questa la
# verifica per TUTTE le funzioni, non solo per quelle di cui ci si ricorda.
assert f "anon non esegue revenue_today (incasso del locale)" \
  "select has_function_privilege('anon','revenue_today(text)','execute')"
assert 0 "nessuna funzione public eseguibile da anon" \
  "select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and has_function_privilege('anon', p.oid, 'execute')"
assert 0 "anon non ha privilegi nemmeno sulle viste" \
  "select count(*) from information_schema.role_table_grants
    where grantee='anon' and table_schema='public'"
assert r "i pagamenti non spariscono cancellando l'ordine" \
  "select confdeltype::text from pg_constraint where conname='payments_order_id_fkey'"

echo "DB OK"
