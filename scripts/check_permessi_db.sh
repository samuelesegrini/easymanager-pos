#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness del Piano 16 (migrazione 00036): il PIN apre un turno lato server, le
# RPC sensibili prendono la persona dal turno e ne controllano i permessi, e
# ogni azione sensibile finisce in un registro che non si modifica.
#
# A differenza degli altri harness, qui la postazione ha un `sub` nel JWT come
# una postazione vera: e' cio' che accende i controlli. Senza `sub` vale il
# contesto di servizio, che gli altri harness continuano a usare.
source "$(dirname "$0")/db_assert.sh"

POSTAZIONE="00000000-0000-4000-8000-0000000000c1"

# La postazione, con il suo utente di autenticazione.
come() {
  local ruolo="$1" utente="${2:-$POSTAZIONE}"
  cat <<SQL
set local "request.jwt.claims" = '{"sub":"$utente","app_metadata":{"station_role":"$ruolo"}}';
set local role authenticated;
SQL
}

# Esegue un'espressione senza stamparne il risultato: in `psql -tA` anche una
# funzione `void` lascia una riga vuota, che sporcherebbe il confronto.
fai() {
  printf 'do $f$ begin perform %s; end $f$;\n' "$1"
}

# Entra con il PIN: e' cio' che fa l'app sbloccando la postazione.
entra() {
  fai "verify_pin((select id from staff where name = '$1'), '$2')"
}

# Un tavolo e un conto aperto con una Bruschetta, da proprietario; l'ordine
# resta in em36.order.
conto_aperto() {
  cat <<'SQL'
do $$
declare v_room uuid; v_table uuid; v_order uuid; v_sub uuid;
begin
  insert into rooms (name) values ('Sala permessi') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'PERMESSI', 4) returning id into v_table;
  insert into orders (table_id, channel, covers, status) values (v_table, 'sala', 2, 'aperto')
    returning id into v_order;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_order)
    returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, quantity)
  values (v_sub, v_order, (select id from menu_items where name = 'Bruschetta'), 'x', 0, 'x', 2);
  perform set_config('em36.order', v_order::text, true);
end $$;
SQL
}

ORDINE="current_setting('em36.order')::uuid"

# 1. IL TURNO ----------------------------------------------------------------

assert "Anna" "il turno aperto dice chi e' in cassa" "
begin;
$(come cassa)
$(entra Anna 2222)
select name from staff where id = current_staff_id();
rollback;"

assert "f|0" "il PIN sbagliato non apre niente" "
begin;
$(come cassa)
select (case when verify_pin((select id from staff where name = 'Anna'), '0000') then 't' else 'f' end) || '|' ||
       (select count(*) from staff_sessions where station_user_id = '$POSTAZIONE');
rollback;"

assert "1|Mario" "chi entra dopo chiude il turno di prima" "
begin;
$(come cassa)
$(entra Anna 2222)
$(entra Mario 1111)
reset role;
select (select count(*) from staff_sessions where station_user_id = '$POSTAZIONE' and closed_at is null)
       || '|' || (select s.name from staff_sessions t join staff s on s.id = t.staff_id
                   where t.station_user_id = '$POSTAZIONE' and t.closed_at is null);
rollback;"

assert "" "un turno chiuso a fine servizio non agisce piu'" "
begin;
$(come cassa)
$(entra Anna 2222)
$(fai "end_staff_session()")
select current_staff_id();
rollback;"

assert "" "un turno dimenticato aperto da piu' di sedici ore non vale" "
begin;
insert into staff_sessions (station_user_id, staff_id, opened_at)
  values ('$POSTAZIONE', (select id from staff where name = 'Anna'), now() - interval '17 hours');
$(come cassa)
select current_staff_id();
rollback;"

# 2. SENZA TURNO, NIENTE -----------------------------------------------------

assert_sql_fails_with 42501 "una postazione senza turno non incassa" "
begin;
$(conto_aperto)
$(come cassa)
select record_payment($ORDINE, 'contanti', 100, null, null, null, null);
rollback;"

assert_sql_fails_with 42501 "una postazione senza turno non annulla" "
begin;
$(conto_aperto)
$(come cassa)
select cancel_order($ORDINE);
rollback;"

# 3. I PERMESSI --------------------------------------------------------------

assert_sql_fails_with 42501 "un cameriere non incassa" "
begin;
$(conto_aperto)
$(come cassa)
$(entra Mario 1111)
select record_payment($ORDINE, 'contanti', 100, null, null, null, null);
rollback;"

assert_sql_fails_with 42501 "un cameriere non annulla un conto" "
begin;
$(conto_aperto)
$(come sala)
$(entra Mario 1111)
select cancel_order($ORDINE);
rollback;"

assert t "la cassiera ha sconto, annulla_conto e reso (dalla 00036, o dal seed)" "
select permissions @> '{cassiere,sconto,annulla_conto,reso}' from staff where name = 'Anna'"
assert f "il cameriere no" "
select permissions && '{sconto,annulla_conto,reso}' from staff where name = 'Mario'"

assert "Anna|1300" "la cassiera annulla, e il registro sa chi e quanto" "
begin;
$(conto_aperto)
$(come cassa)
$(entra Anna 2222)
$(fai "cancel_order($ORDINE)")
reset role;
select s.name || '|' || l.amount_cents from action_log l join staff s on s.id = l.staff_id
 where l.action = 'annullamento' and l.order_id = $ORDINE;
rollback;"

assert t "il titolare puo' tutto senza elencare ogni permesso" "
begin;
$(come admin)
$(entra Titolare 9999)
select has_permission('annulla_conto') and has_permission('reso') and has_permission('cassiere');
rollback;"

# 4. L'IDENTITA' LA DICE IL TURNO, NON IL CLIENT -----------------------------

assert "Anna" "lo sconto dichiarato a nome di Mario resta di Anna" "
begin;
$(conto_aperto)
$(come cassa)
$(entra Anna 2222)
$(fai "apply_order_discount($ORDINE, 100, (select id from staff where name = 'Mario'), 'amico')")
reset role;
select s.name from orders o join staff s on s.id = o.discount_staff_id where o.id = $ORDINE;
rollback;"

assert "Anna" "il pagamento dichiarato a nome di Mario resta di Anna" "
begin;
$(conto_aperto)
$(come cassa)
$(entra Anna 2222)
$(fai "record_payment($ORDINE, 'contanti', 100, null, null, (select id from staff where name = 'Mario'), null)")
reset role;
select s.name from payments p join staff s on s.id = p.staff_id where p.order_id = $ORDINE;
rollback;"

# 5. IL REGISTRO -------------------------------------------------------------

assert "turno_aperto,pin_errato" "entrare e sbagliare il PIN restano scritti" "
begin;
$(come cassa)
$(entra Anna 2222)
$(entra Mario 0000)
reset role;
select string_agg(action, ',' order by id) from action_log where station_user_id = '$POSTAZIONE';
rollback;"

assert "sconto|100|amico" "lo sconto si registra con importo e motivo" "
begin;
$(conto_aperto)
$(come cassa)
$(entra Anna 2222)
$(fai "apply_order_discount($ORDINE, 100, null, 'amico')")
reset role;
select action || '|' || amount_cents || '|' || (detail->>'motivo')
  from action_log where order_id = $ORDINE;
rollback;"

assert_sql_fails_with 42501 "il registro non si corregge, nemmeno dal proprietario" "
begin;
insert into action_log (action) values ('turno_aperto');
update action_log set action = 'turno_chiuso';
rollback;"

assert_sql_fails_with 42501 "il registro non si cancella" "
begin;
insert into action_log (action) values ('turno_aperto');
delete from action_log;
rollback;"

assert 0 "la cassa non legge il registro" "
begin;
insert into action_log (action) values ('turno_aperto');
$(come cassa)
select count(*) from action_log;
rollback;"

assert_sql_fails_with 42501 "la cassa non sfoglia il registro" "
begin;
$(come cassa)
select * from action_log_between(now() - interval '1 day', now());
rollback;"

assert "Anna|turno_aperto" "il titolare sfoglia il registro con i nomi" "
begin;
$(come cassa)
$(entra Anna 2222)
$(come admin 00000000-0000-4000-8000-0000000000a1)
select staff_name || '|' || action from action_log_between(now() - interval '1 minute', now() + interval '1 minute')
 where station_role = 'cassa' limit 1;
rollback;"

assert "prezzo_libero|500" "una riga a prezzo libero si registra" "
begin;
$(conto_aperto)
insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                         unit_price_cents, department, quantity, price_override_cents)
select submission_id, order_id, menu_item_id, 'x', 0, 'x', 1, 500
  from order_lines where order_id = $ORDINE limit 1;
select action || '|' || amount_cents from action_log
 where order_id = $ORDINE and action = 'prezzo_libero';
rollback;"

# 6. IL CONFINE --------------------------------------------------------------

assert f "anon non chiude turni" \
  "select has_function_privilege('anon','end_staff_session()','execute')"
assert f "anon non interroga i permessi" \
  "select has_function_privilege('anon','has_permission(text)','execute')"
assert f "le postazioni non vedono lo schema interno" \
  "select has_schema_privilege('authenticated','interno','usage')"
assert f "le postazioni non scrivono il registro" \
  "select has_table_privilege('authenticated','action_log','insert')"
assert f "le postazioni non scrivono i turni" \
  "select has_table_privilege('authenticated','staff_sessions','insert')"
assert 0 "le RPC spostate non sono piu' esposte" "
select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'interno' and has_function_privilege('authenticated', p.oid, 'execute')"

# 7. LO STATO DEL CONTO LO CAMBIANO SOLO LE RPC (00038) -----------------------

for stato in chiuso annullato; do
  assert_sql_fails_with 42501 "una PATCH diretta non mette un conto in '$stato'" "
begin;
$(conto_aperto)
$(come sala)
$(entra Mario 1111)
update orders set status = '$stato', closed_at = now() - interval '3 days' where id = $ORDINE;
rollback;"
done

assert_sql_fails_with 42501 "una postazione senza turno non lascia in sospeso" "
begin;
$(conto_aperto)
insert into customers (name) values ('Habitue 38');
$(come cassa)
select suspend_order($ORDINE, (select id from customers where name = 'Habitue 38'));
rollback;"

assert_sql_fails_with 42501 "un cameriere non lascia in sospeso" "
begin;
$(conto_aperto)
insert into customers (name) values ('Habitue 38');
$(come cassa)
$(entra Mario 1111)
select suspend_order($ORDINE, (select id from customers where name = 'Habitue 38'));
rollback;"

assert "Anna|1300" "la cassiera lascia in sospeso, e il registro sa chi e quanto" "
begin;
$(conto_aperto)
insert into customers (name) values ('Habitue 38');
$(come cassa)
$(entra Anna 2222)
$(fai "suspend_order($ORDINE, (select id from customers where name = 'Habitue 38'))")
reset role;
select s.name || '|' || l.amount_cents from action_log l join staff s on s.id = l.staff_id
 where l.action = 'sospeso' and l.order_id = $ORDINE;
rollback;"

echo "OK: identita', permessi e registro"
