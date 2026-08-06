#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00025_tempi_di_riga: quando una riga cambia stato,
# e non solo che stato ha.
source "$(dirname "$0")/db_assert.sh"

# Sala e tavolo nascono dentro ogni transazione, come negli altri harness:
# asserire sul seed condiviso si romperebbe appena un'altra suite lascia un
# ordine aperto su quel tavolo. Questa parte gira da proprietario, prima di
# assumere il ruolo della postazione.
prepara_tavolo() {
  cat <<'SQL'
do $$
declare v_room uuid;
begin
  insert into rooms (name) values ('Sala tempi') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'TEMPI', 4);
end $$;
SQL
}

# Una riga di comanda da una Bruschetta (piatto senza ricetta, per non muovere
# il magazzino di un'altra suite). Va eseguita **dopo** aver assunto il ruolo di
# postazione: submit_order rifiuta chi non ha uno station_role. Lascia la riga
# in em25.line.
prepara_riga() {
  cat <<'SQL'
do $$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'TEMPI'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  perform set_config('em25.line',
    (select id::text from order_lines where submission_id = v_sub limit 1), true);
end $$;
SQL
}

# L'intestazione comune: tavolo, ruolo di postazione, riga di comanda.
in_servizio() {
  local ruolo="${1:-cucina}"
  cat <<SQL
$(prepara_tavolo)
set local "request.jwt.claims" = '{"app_metadata":{"station_role":"$ruolo"}}';
set local role authenticated;
$(prepara_riga)
SQL
}

# 1. LE COLONNE ESISTONO E NASCONO VUOTE --------------------------------------

assert t "le tre colonne esistono e sono nullable" "
select count(*) = 3 from information_schema.columns
 where table_name = 'order_lines'
   and column_name in ('started_at','ready_at','served_at')
   and is_nullable = 'YES'"

assert t "una riga appena inviata non ha ancora nessun tempo" "
begin;
$(in_servizio cassa)
select started_at is null and ready_at is null and served_at is null
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

# 2. IL TRIGGER TIMBRA IL PASSAGGIO -------------------------------------------

assert t "in_preparazione timbra started_at e lascia gli altri due vuoti" "
begin;
$(in_servizio cassa)
update order_lines set status = 'in_preparazione'
 where id = current_setting('em25.line')::uuid;
select started_at is not null and ready_at is null and served_at is null
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

assert t "il percorso completo timbra tutti e tre, in ordine crescente" "
begin;
$(in_servizio cassa)
update order_lines set status = 'in_preparazione' where id = current_setting('em25.line')::uuid;
update order_lines set status = 'pronta'          where id = current_setting('em25.line')::uuid;
update order_lines set status = 'servita'         where id = current_setting('em25.line')::uuid;
select started_at <= ready_at and ready_at <= served_at
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

# 3. IDEMPOTENZA: IL PRIMO ISTANTE E' QUELLO VERO -----------------------------
# Due camerieri sullo stesso piatto, o un retry della coda offline, non devono
# riscrivere il momento in cui la cosa e' successa davvero.

assert t "ripetere lo stesso stato non riscrive l'istante gia' timbrato" "
begin;
$(in_servizio cassa)
update order_lines set status = 'pronta' where id = current_setting('em25.line')::uuid;
do \$\$ begin
  perform set_config('em25.primo',
    (select ready_at::text from order_lines where id = current_setting('em25.line')::uuid), true);
end \$\$;
update order_lines set status = 'inviata' where id = current_setting('em25.line')::uuid;
update order_lines set status = 'pronta'  where id = current_setting('em25.line')::uuid;
select ready_at::text = current_setting('em25.primo')
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

# 4. GLI STATI SALTATI RESTANO NULLI, NON INVENTATI ---------------------------
# La cucina che non usa il primo tap va da 'inviata' a 'pronta'. started_at
# resta nullo: e' l'unica risposta onesta, non lo sappiamo.

assert t "saltare in_preparazione lascia started_at nullo" "
begin;
$(in_servizio cassa)
update order_lines set status = 'pronta' where id = current_setting('em25.line')::uuid;
select started_at is null and ready_at is not null
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

# 5. UN UPDATE CHE NON TOCCA LO STATO NON TIMBRA NIENTE -----------------------

assert t "riscrivere lo stesso stato non timbra" "
begin;
$(in_servizio cassa)
update order_lines set status = status where id = current_setting('em25.line')::uuid;
select started_at is null and ready_at is null and served_at is null
  from order_lines where id = current_setting('em25.line')::uuid;
rollback;"

# 6. IL CONFINE: I TEMPI NON SI DICHIARANO DAL CLIENT -------------------------
# La grant della 00003 e' per colonna (`update (status)`) e aggiungere colonne
# non la allarga. Un iPad non puo' dichiarare di aver servito un piatto tre
# minuti prima di quando l'ha servito davvero.

assert f "authenticated non ha update su started_at" \
  "select has_column_privilege('authenticated','order_lines','started_at','update')"
assert f "authenticated non ha update su ready_at" \
  "select has_column_privilege('authenticated','order_lines','ready_at','update')"
assert f "authenticated non ha update su served_at" \
  "select has_column_privilege('authenticated','order_lines','served_at','update')"
assert t "authenticated conserva update su status" \
  "select has_column_privilege('authenticated','order_lines','status','update')"

assert_sql_fails_with 42501 "una postazione non puo' antidatare ready_at" "
begin;
$(in_servizio cucina)
update order_lines set ready_at = now() - interval '10 minutes'
 where id = current_setting('em25.line')::uuid;
rollback;"

# 7. LA FUNZIONE NON E' CHIAMABILE IN RPC -------------------------------------

assert f "stamp_line_status non e' eseguibile da authenticated" \
  "select has_function_privilege('authenticated','stamp_line_status()','execute')"

echo "OK: 00025_tempi_di_riga"
