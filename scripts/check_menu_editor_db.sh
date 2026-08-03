#!/bin/bash
set -euo pipefail

# Harness delle migrazioni 00014_menu_editor e 00015_menu_editor_fix: allergeni
# chiusi, esaurito di giornata, coperto per sala, override di riga.
#
# psql non e' installato sull'host: ogni query passa dal container Postgres che
# `supabase start` lancia, come negli altri harness.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

# -q toglie i tag di comando (BEGIN/UPDATE 1/ROLLBACK): senza, un confronto
# esatto su uno script multi-statement non sarebbe mai possibile.
db_query() { docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then echo "FAIL: $label -- doveva fallire" >&2; exit 1; fi
}
# assert_sql_fails ingoia qualunque errore: un refuso nella query o una tabella
# inesistente lo farebbero passare esattamente come il rifiuto atteso. Dove il
# test protegge il denaro (o un confine di ruolo) si pretende l'SQLSTATE.
# psql lo stampa solo con VERBOSITY verbose, nella forma "ERROR:  42501: ...".
assert_sql_fails_with() {
  local expected="$1" label="$2" sql="$3" out
  if out="$(docker exec -i "$CONTAINER" psql -q -v VERBOSITY=verbose \
              -U postgres -d postgres -tAc "$sql" 2>&1)"; then
    echo "FAIL: $label -- doveva fallire con SQLSTATE $expected" >&2; exit 1
  fi
  case "$out" in
    *"ERROR:  ${expected}:"*) : ;;
    *) echo "FAIL: $label -- atteso SQLSTATE $expected, ottenuto: $out" >&2; exit 1 ;;
  esac
}

# 1. Allergeni: insieme chiuso. -----------------------------------------------
assert_sql_fails_with 23514 "un allergene fuori elenco viene rifiutato" "
begin;
update menu_items set allergens = array['pinolo'] where name = 'Margherita';
rollback;"
assert_sql_succeeds "i 14 allergeni di legge sono accettati" "
begin;
update menu_items set allergens = array['glutine','latte'] where name = 'Margherita';
update menu_items set allergens = array['glutine','crostacei','uova','pesce',
  'arachidi','soia','latte','frutta_a_guscio','sedano','senape','sesamo',
  'solfiti','lupini','molluschi'] where name = 'Margherita';
rollback;"
# La normalizzazione una-tantum di 00014 (righe 11-51) ha girato su un DB senza
# un solo allergene: il seed non ne popola nessuno, quindi in produzione girera'
# per la prima volta su dati veri. Il blocco non e' rieseguibile, la sua regola
# si': `normalizza_allergene` e' quella stessa regola, estratta in 00015.
assert "glutine|frutta_a_guscio|solfiti|pinolo|<scartato>" \
  "la normalizzazione degli allergeni: bordi, maiuscole, sinonimi, ignoto, vuoto" "
select concat_ws('|',
  normalizza_allergene('Glutine '),
  normalizza_allergene(' Frutta Secca'),
  normalizza_allergene('anidride solforosa'),
  normalizza_allergene('pinolo'),
  coalesce(normalizza_allergene(''), '<scartato>'))"
# 'pinolo' esce normalizzato ma non e' uno dei 14: e' il caso che il blocco
# originale archiviava nel registro e toglieva dal piatto.
assert f "un allergene non riconosciuto non entra nell'insieme di legge" "
select normalizza_allergene('pinolo') = any (array['glutine','crostacei','uova',
  'pesce','arachidi','soia','latte','frutta_a_guscio','sedano','senape','sesamo',
  'solfiti','lupini','molluschi'])"
assert t "i sinonimi normalizzati cadono dentro l'insieme di legge" "
select normalizza_allergene(' Frutta Secca') = any (array['glutine','crostacei',
  'uova','pesce','arachidi','soia','latte','frutta_a_guscio','sedano','senape',
  'sesamo','solfiti','lupini','molluschi'])"
assert f "normalizza_allergene non e' esposta ad anon" \
  "select has_function_privilege('anon','normalizza_allergene(text)','execute')"

# Il registro degli scarti serve al titolare per ricontrollare i piatti toccati:
# se non lo legge nessuno la promessa e' vuota. Lo legge la sola postazione admin.
assert t "il registro degli allergeni scartati e' leggibile dall'app" \
  "select has_table_privilege('authenticated','menu_allergen_migration_log','select')"
assert f "...ma non scrivibile: e' un log, non un quaderno" \
  "select has_table_privilege('authenticated','menu_allergen_migration_log','insert')"
assert 1 "il titolare legge il registro degli allergeni scartati" "
begin;
insert into menu_allergen_migration_log (menu_item_id, dropped)
  select id, 'em15-prova' from menu_items where name = 'Margherita';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
select count(*) from menu_allergen_migration_log where dropped = 'em15-prova';
rollback;"
assert 0 "una postazione di sala non legge il registro" "
begin;
insert into menu_allergen_migration_log (menu_item_id, dropped)
  select id, 'em15-prova' from menu_items where name = 'Margherita';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select count(*) from menu_allergen_migration_log where dropped = 'em15-prova';
rollback;"
assert t "il registro ha una chiave primaria" "
select exists (select 1 from pg_constraint
  where conrelid = 'menu_allergen_migration_log'::regclass and contype = 'p')"
assert t "ogni scarto porta la sua data" "
select exists (select 1 from information_schema.columns
  where table_name = 'menu_allergen_migration_log' and column_name = 'created_at'
    and is_nullable = 'NO')"

# 2. Esaurito di giornata. ----------------------------------------------------
assert t "un piatto segnato esaurito oggi risulta esaurito" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"
assert f "un esaurito di ieri non blocca piu' la vendita di oggi" "
begin;
update menu_items set sold_out = true, sold_out_at = now() - interval '1 day'
  where name = 'Margherita';
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"
assert f "riattivare il piatto cancella il timbro" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
  perform set_sold_out(id, false) from menu_items where name = 'Margherita';
end \$\$;
select sold_out_at is not null from menu_items where name = 'Margherita';
rollback;"
assert_sql_fails "il piatto esaurito oggi non entra in comanda" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$ begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = 'D1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
end \$\$;
rollback;"

# 3. Coperto per sala, congelato sull'ordine. ---------------------------------
# La sala di prova nasce dentro la transazione: asserire sul seed condiviso
# ('select id from tables limit 1') si romperebbe appena un altro test lascia
# un ordine aperto su quel tavolo.
assert 250 "l'ordine congela il coperto della sala all'apertura" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'C1', 2) returning id into v_table;
  perform set_config('em14.room', v_room::text, true);
  perform set_config('em14.table', v_table::text, true);
end \$\$;
-- Dal 00017 il coperto lo imposta solo l'admin: e' l'unico ruolo che ha una
-- schermata per farlo. Prima la policy era aperta anche a sala e cassa.
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
do \$\$
begin
  update rooms set cover_charge_cents = 250 where id = current_setting('em14.room')::uuid;
  if not found then raise exception 'l''admin non ha potuto impostare il coperto'; end if;
  perform set_config('em14.order', open_order(current_setting('em14.table')::uuid, 2,
    (select id from staff where name = 'Mario'))::text, true);
end \$\$;
select cover_charge_cents from orders where id = current_setting('em14.order')::uuid;
rollback;"
# "Congelato" vuol dire questo: ritoccare il listino della sala a meta' servizio
# non riscrive i conti gia' aperti.
assert 250 "il coperto ritoccato dopo l'apertura non muove l'ordine" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name) values ('Prova congelamento') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'C2', 2) returning id into v_table;
  perform set_config('em14.room', v_room::text, true);
  perform set_config('em14.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
do \$\$
begin
  update rooms set cover_charge_cents = 250 where id = current_setting('em14.room')::uuid;
  perform set_config('em14.order', open_order(current_setting('em14.table')::uuid, 2,
    (select id from staff where name = 'Mario'))::text, true);
  update rooms set cover_charge_cents = 400 where id = current_setting('em14.room')::uuid;
end \$\$;
select cover_charge_cents from orders where id = current_setting('em14.order')::uuid;
rollback;"
# Dal 00017 la sala non tocca `rooms` per niente: la policy non la include, e
# una UPDATE filtrata da RLS non solleva, semplicemente non trova righe. Si
# asserisce quindi sul fatto, non su un codice d'errore.
assert 0 "la sala non cambia il nome di una sala" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  perform set_config('em14.room', v_room::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
with tocca as (
  update rooms set name = 'Rinominata'
   where id = current_setting('em14.room')::uuid returning 1)
select count(*) from tocca;
rollback;"

# Il guardiano e' fail-closed: non elenca le colonne vietate (sarebbe una
# blacklist, e la prima colonna aggiunta a `rooms` domani nascerebbe scrivibile
# dall'admin), consente solo il caso in cui nient'altro che il coperto e'
# cambiato. Si simula la migrazione futura dentro la transazione.
assert_sql_fails_with 42501 "una colonna futura di rooms nasce protetta" "
begin;
alter table rooms add column colonna_futura text;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova colonna futura') returning id into v_room;
  perform set_config('em14.room', v_room::text, true);
end \$\$;
-- Il guardiano sorveglia i ruoli NON admin, che dal 00017 non hanno piu' la
-- policy: la si riapre qui dentro per provare che, se un domani la si
-- riallargasse, il trigger resta la seconda linea di difesa.
create policy prova_sala_rooms on rooms for update to authenticated
  using (station_role() = 'sala') with check (station_role() = 'sala');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
update rooms set colonna_futura = 'x' where id = current_setting('em14.room')::uuid;
rollback;"
# ...e il guardiano del coperto non deve aver tolto la sala all'admin.
assert_sql_succeeds "l'admin resta padrone della sala" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  perform set_config('em14.room', v_room::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
update rooms set name = 'Rinominata', cover_charge_cents = 150
  where id = current_setting('em14.room')::uuid;
rollback;"

# 4. Override di riga. --------------------------------------------------------
assert_sql_succeeds "con permesso prezzo_libero l'override passa e vince sul listino" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid; v_item uuid; v_name text; v_price int; v_sub uuid := gen_random_uuid();
begin
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';
  perform submit_order(v_sub, (select id from tables where name = '1'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', v_item, 'quantity', 1,
      'name_override', 'Margherita senza mozzarella',
      'price_override_cents', 500)));
  select item_name, unit_price_cents into v_name, v_price
    from order_lines where submission_id = v_sub;
  if v_name <> 'Margherita senza mozzarella' then raise exception 'nome non sovrascritto'; end if;
  if v_price <> 500 then raise exception 'prezzo non sovrascritto: %', v_price; end if;
end
\$\$;
rollback;"
assert_sql_fails_with 42501 "senza permesso l'override di prezzo viene rifiutato" "
begin;
update staff set permissions = array[]::text[] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  perform submit_order(gen_random_uuid(), (select id from tables where name = '2'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
end
\$\$;
rollback;"
# Il permesso vale finche' la persona lavora qui: un UUID non scade, un
# licenziamento si'. Chi e' disattivato non autorizza piu' il prezzo libero.
assert_sql_fails_with 42501 "uno staff disattivato non autorizza il prezzo libero" "
begin;
update staff set permissions = array['prezzo_libero'], active = false
  where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  perform submit_order(gen_random_uuid(), (select id from tables where name = '2'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
end
\$\$;
rollback;"
assert_sql_succeeds "il nome si sovrascrive anche senza permesso: non tocca il denaro" "
begin;
update staff set permissions = array[]::text[] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  perform submit_order(gen_random_uuid(), (select id from tables where name = '3'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'name_override', 'Margherita ben cotta')));
end
\$\$;
rollback;"
# I due campi nuovi allargano la whitelist della submission di due posti, non la
# spalancano: quello che il client manda in piu' resta un errore.
assert_sql_fails "un campo riga sconosciuto resta rifiutato" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'unit_price_cents', 1)));
end
\$\$;
rollback;"
# L'override e' una deroga al momento dell'invio, non una porta per riscrivere
# il conto dopo che il piatto e' uscito.
assert_sql_fails "l'override non si puo' cambiare a riga inviata" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '4'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
  perform set_config('em14.line',
    (select id::text from order_lines where submission_id = v_sub), true);
end
\$\$;
reset role;
update order_lines set price_override_cents = 100
  where id = current_setting('em14.line')::uuid;
rollback;"

# --- Rifiniture 00017 -------------------------------------------------------
assert_sql_fails_with 23514 "un nome concordato lunghissimo non arriva alla stampante fiscale" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Titolare';
  perform submit_order(gen_random_uuid(), (select id from tables limit 1), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'name_override', repeat('x', 61))));
end
\$\$;
rollback;"

assert_sql_succeeds "un nome concordato di lunghezza normale passa" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Titolare';
  perform submit_order(gen_random_uuid(), (select id from tables limit 1), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'name_override', 'Margherita ben cotta')));
end
\$\$;
rollback;"

# RLS filtra le UPDATE invece di sollevare: si asserisce sulle righe toccate.
assert 0 "la cassa non cambia il coperto: dal 00017 e' solo dell'admin" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
with tocca as (update rooms set cover_charge_cents = 300 returning 1)
select count(*) from tocca;
rollback;"

assert_sql_succeeds "l'admin il coperto lo cambia" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
update rooms set cover_charge_cents = 300;
rollback;"

echo "MENU EDITOR DB OK"
