#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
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

assert t "btree_gist installata" \
  "select count(*)=1 from pg_extension where extname='btree_gist'"
assert t "vincolo anti-sovrapposizione presente" \
  "select count(*)=1 from pg_constraint where conname='reservations_no_overlap'"
assert f "authenticated non inserisce prenotazioni a mano" \
  "select has_table_privilege('authenticated','reservations','insert')"

assert_sql_succeeds "doppia prenotazione rifiutata dal DB; no_show libera lo slot" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_first uuid; v_second uuid;
  v_start timestamptz := date_trunc('hour', now()) + interval '1 day';
begin
  select id into v_table from tables where name='1';

  v_first := save_reservation(null, 'Rossi', '333', v_start, v_start + interval '2 hours',
                              4, v_table, null, null);

  -- Stesso tavolo, orario accavallato: deve essere RIFIUTATO dal vincolo.
  begin
    perform save_reservation(null, 'Bianchi', '334',
                             v_start + interval '1 hour', v_start + interval '3 hours',
                             2, v_table, null, null);
    raise exception 'doppia prenotazione accettata';
  exception when exclusion_violation then null;
  end;

  -- Orario NON accavallato sullo stesso tavolo: deve passare.
  v_second := save_reservation(null, 'Verdi', '335',
                               v_start + interval '3 hours', v_start + interval '4 hours',
                               2, v_table, null, null);
  if v_second is null then raise exception 'slot libero rifiutato'; end if;

  -- Un no_show non occupa più lo slot: la stessa finestra torna prenotabile.
  perform set_reservation_status(v_first, 'no_show');
  if save_reservation(null, 'Neri', '336', v_start, v_start + interval '2 hours',
                      4, v_table, null, null) is null then
    raise exception 'slot non liberato dal no_show';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "il tavolo prenotato a breve si vede in table_status" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare v_table uuid;
begin
  select id into v_table from tables where name='2';
  perform save_reservation(null, 'Imminente', '337',
                           now() + interval '20 minutes', now() + interval '2 hours',
                           2, v_table, null, null);
  if (select reserved_name from table_status where table_id = v_table) <> 'Imminente' then
    raise exception 'badge prenotato assente in table_status';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "seat_reservation apre il conto e segna arrivata" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare v_table uuid; v_staff uuid; v_res uuid; v_order uuid;
begin
  select id into v_table from tables where name='D1';
  select id into v_staff from staff where name='Mario';
  v_res := save_reservation(null, 'Arrivo', '338', now() + interval '10 minutes',
                            now() + interval '2 hours', 2, v_table, null, null);
  v_order := seat_reservation(v_res, v_staff);
  if v_order is null then raise exception 'seat_reservation non ha aperto il conto'; end if;
  if (select status from reservations where id = v_res) <> 'arrivata' then
    raise exception 'prenotazione non segnata arrivata';
  end if;
  if not exists (select 1 from orders where id = v_order and table_id = v_table
                 and status = 'aperto') then
    raise exception 'ordine non aperto sul tavolo prenotato';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "la cucina non prenota" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
set local role authenticated;
do \$\$
begin
  begin
    perform save_reservation(null, 'X', null, now(), now() + interval '1 hour',
                             2, null, null, null);
    raise exception 'cucina ha prenotato';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "RESERVATIONS DB OK"
