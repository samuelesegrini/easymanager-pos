#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00021_sospesi: il conto in capo a una persona, il
# saldo che ne resta, e l'incasso che arriva giorni dopo.
source "$(dirname "$0")/db_assert.sh"

# Sala e tavolo nascono dentro ogni transazione: asserire sul seed condiviso si
# romperebbe appena un'altra suite lascia un ordine aperto su quel tavolo.
prepara_tavolo() {
  cat <<'SQL'
do $$
declare v_room uuid;
begin
  insert into rooms (name) values ('Sala sospesi') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'SOSPESO', 4);
end $$;
SQL
}

# Un conto da una Bruschetta (piatto senza ricetta, per non muovere il magazzino
# di un'altra suite). Lascia l'ordine in em21.order e il dovuto in em21.dovuto.
prepara_conto() {
  cat <<'SQL'
do $$
declare v_sub uuid := gen_random_uuid(); v_order uuid; v_dovuto bigint;
begin
  perform submit_order(v_sub, (select id from tables where name = 'SOSPESO'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  -- Non da `order_submissions`: la select su quella tabella e' revocata ad
  -- authenticated dal 00003, e qui si gira proprio come authenticated.
  select order_id into v_order from order_lines where submission_id = v_sub limit 1;
  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_dovuto
    from order_lines where order_id = v_order;
  select v_dovuto + covers::bigint * cover_charge_cents into v_dovuto
    from orders where id = v_order;
  perform set_config('em21.order', v_order::text, true);
  perform set_config('em21.dovuto', v_dovuto::text, true);
end $$;
SQL
}

# 1. SOSPENDERE ---------------------------------------------------------------
assert chiuso "sospendere chiude il conto e libera il tavolo" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select status from orders where id = current_setting('em21.order')::uuid;
rollback;"

assert 0 "...e il tavolo risulta libero nella vista" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select count(*) from table_status where name = 'SOSPESO' and occupied;
rollback;"

assert t "il conto sospeso resta in capo al cliente" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select settled_customer_id = (select id from customers limit 1)
  from orders where id = current_setting('em21.order')::uuid;
rollback;"

assert t "il saldo del cliente e' esattamente quello che deve" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
select balance_cents = current_setting('em21.dovuto')::bigint
  from customer_open_balance where customer_id = (select id from customers limit 1);
rollback;"

assert_sql_fails_with 23514 "un conto gia' saldato non si sospende" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         current_setting('em21.dovuto')::int, null, null, null, null);
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
rollback;"

assert_sql_fails_with 23503 "non si sospende in capo a un cliente che non esiste" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
select suspend_order(current_setting('em21.order')::uuid, gen_random_uuid());
rollback;"

assert_sql_fails_with 42501 "la sala non sospende conti" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select suspend_order(gen_random_uuid(), gen_random_uuid());
rollback;"

assert 0 "il cliente che non deve niente non compare fra i sospesi" "
begin;
select count(*) from customer_open_balance
 where customer_id = (select id from customers limit 1);
rollback;"

# Un cliente che deve dei soldi non si cancella: il debito e' suo, e sparirebbe
# con lui. Il contrasto con `payments.customer_id` (che e' `on delete set null`)
# e' voluto: li' si perde l'attribuzione dei punti, qui si perderebbe un credito.
assert_sql_fails "un cliente con un conto sospeso non si cancella" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
reset role;
delete from customers where id = (select id from customers limit 1);
rollback;"

# 2. SALDARE, GIORNI DOPO -----------------------------------------------------
assert 0 "saldare un sospeso azzera il debito" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         current_setting('em21.dovuto')::int, null, null, null, null);
end \$\$;
select count(*) from customer_open_balance
 where customer_id = (select id from customers limit 1);
rollback;"

assert t "un acconto lascia scoperto solo il resto" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         100, null, null, null, null);
end \$\$;
select balance_cents = current_setting('em21.dovuto')::bigint - 100
  from customer_open_balance where customer_id = (select id from customers limit 1);
rollback;"

# Un importo digitato storto creerebbe un credito fantasma che nessuna schermata
# mostra: meglio rifiutarlo.
assert_sql_fails_with 23514 "non si incassa piu' del dovuto su un sospeso" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         current_setting('em21.dovuto')::int + 1, null, null, null, null);
end \$\$;
rollback;"

# L'eccezione e' stretta: vale solo per i sospesi, non riapre i conti chiusi.
assert_sql_fails_with 23514 "un conto chiuso e NON sospeso non riapre alla cassa" "
begin;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         current_setting('em21.dovuto')::int, null, null, null, null);
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         100, null, null, null, null);
end \$\$;
rollback;"

assert_sql_fails_with 23514 "un ordine inesistente non si incassa" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_payment(gen_random_uuid(), 'contanti', 100, null, null, null, null);
rollback;"

# 3. L'INCASSO DI GIORNATA ----------------------------------------------------
# E' la ragione per cui la 00020 ha rifatto revenue_today sui pagamenti.
assert 0 "un sospeso non entra nell'incasso del giorno del pasto" "
begin;
delete from payments; delete from fiscal_documents;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
end \$\$;
reset role;
select revenue_today();
rollback;"

assert 500 "...e ci entra il giorno in cui il cliente paga" "
begin;
delete from payments; delete from fiscal_documents;
$(prepara_tavolo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
$(prepara_conto)
do \$\$
begin
  perform suspend_order(current_setting('em21.order')::uuid,
                        (select id from customers limit 1));
  perform record_payment(current_setting('em21.order')::uuid, 'contanti',
                         500, null, null, null, null);
end \$\$;
reset role;
select revenue_today();
rollback;"

echo "SOSPESI DB OK"
