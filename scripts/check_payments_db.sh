#!/bin/bash
set -euo pipefail

# Gli helper stanno in db_assert.sh, come per gli harness del Piano 10. Prima
# erano copiati qui, senza `-q`: un'asserzione su un valore dentro una
# transazione ci finiva dentro anche i tag di comando (BEGIN, DELETE 0) e non
# poteva combaciare con niente.
cd "$(dirname "$0")/.."
source "$(dirname "$0")/db_assert.sh"

assert f "authenticated non inserisce pagamenti direttamente" \
  "select has_table_privilege('authenticated','payments','insert')"
assert t "record_payment usa security definer" \
  "select prosecdef from pg_proc where oid='public.record_payment(uuid,text,int,text,text,uuid,uuid)'::regprocedure"
assert t "order_lines congela vat_rate" \
  "select has_column_privilege('authenticated','order_lines','vat_rate','select')"

assert_sql_succeeds "record_payment somma, chiude a saldo, e la cucina non incassa" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid; v_total bigint; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents*quantity) into v_total from order_lines where order_id=v_order;
  if (select vat_rate from order_lines where order_id=v_order limit 1) is null then
    raise exception 'vat_rate non congelato'; end if;

  -- pagamento parziale: l'ordine resta aperto
  perform record_payment(v_order,'contanti', (v_total/2)::int, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'aperto' then
    raise exception 'ordine chiuso prima del saldo'; end if;

  -- saldo: l'ordine si chiude (tavolo libero)
  perform record_payment(v_order,'pos', (v_total - v_total/2)::int, 'TXN-1', null, v_staff, null);
  if (select status from orders where id=v_order) <> 'chiuso' then
    raise exception 'ordine non chiuso a saldo'; end if;
  if (select count(*) from payments where order_id=v_order) <> 2 then
    raise exception 'pagamenti non registrati'; end if;

  -- timbro fiscale sull'ultimo pagamento
  perform stamp_fiscal_document(v_order, 'DOC-9');
  if (select fiscal_document from payments where order_id=v_order order by created_at desc limit 1) <> 'DOC-9' then
    raise exception 'documento fiscale non timbrato'; end if;
end
\$\$;

select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
do \$\$
declare v_order uuid;
begin
  select id into v_order from orders where status='aperto' limit 1;
  begin
    perform record_payment(coalesce(v_order, gen_random_uuid()),'contanti',100,null,null,null,null);
    raise exception 'cucina ha incassato';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

# Il coperto (00016). Sta qui e non in un harness nuovo perche' le due funzioni
# in gioco sono `record_payment` — gia' coperta sopra, e il caso del coperto e' la
# stessa storia con un addendo in piu' — e `revenue_today`, che e' l'incasso che
# quei pagamenti producono. Il test sopra, che gira su un tavolo del seed (sala a
# coperto 0), e' anche la non-regressione: senza coperto il conto si chiude
# ancora esattamente sulla somma delle righe.
#
# La sala di prova nasce dentro la transazione e prima di `set local role`
# (inserire in `rooms` vuole l'admin): asserire sul seed condiviso si romperebbe
# appena un altro test lascia un ordine aperto su quel tavolo.
assert_sql_succeeds "il coperto e' dovuto e finisce nell'incasso di giornata" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, cover_charge_cents) values ('Prova coperto conto', 250)
    returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'K9', 4) returning id into v_table;
  perform set_config('em16.table', v_table::text, true);
end \$\$;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_staff uuid; v_item uuid; v_order uuid; v_lines bigint; v_sub uuid := gen_random_uuid();
  v_before bigint; v_after bigint;
begin
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, current_setting('em16.table')::uuid, 4, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents::bigint*quantity) into v_lines from order_lines where order_id=v_order;
  if (select cover_charge_cents from orders where id=v_order) <> 250 then
    raise exception 'coperto non congelato sull''ordine'; end if;

  -- Il metro si prende PRIMA del primo incasso. Dalla 00020 revenue_today
  -- conta i pagamenti della giornata invece delle righe degli ordini chiusi:
  -- misurando da meta' strada si vedrebbe il solo coperto, e l'asserzione
  -- fallirebbe per il modo in cui e' scritta, non per un difetto vero.
  -- (Niente apici inversi qui dentro: la stringa e' fra virgolette in bash, e
  --  un backtick diventerebbe una sostituzione di comando.)
  select revenue_today() into v_before;

  -- Pagate le sole righe: mancano ancora 4 coperti a 2,50. Prima della 00016
  -- qui l'ordine si chiudeva, e i 10,00 non li incassava nessuno.
  perform record_payment(v_order,'contanti', v_lines::int, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'aperto' then
    raise exception 'ordine chiuso col coperto non incassato'; end if;

  perform record_payment(v_order,'contanti', 1000, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'chiuso' then
    raise exception 'ordine non chiuso a saldo del coperto'; end if;

  -- L'incasso del titolare cresce di righe + coperto, non delle sole righe.
  select revenue_today() into v_after;
  if v_after - v_before <> v_lines + 1000 then
    raise exception 'incasso di giornata senza coperto: % invece di %',
      v_after - v_before, v_lines + 1000; end if;
end
\$\$;
rollback;"

# Il coperto si moltiplica per i coperti, non per il numero di piatti: due righe
# sullo stesso ordine non devono raddoppiarlo (la vecchia join di 00005 lo avrebbe
# fatto).
#
# Dalla 00020 il posto dove questo puo' ancora rompersi non e' piu'
# `revenue_today` — che i piatti non li guarda proprio — ma il DOVUTO calcolato
# da `record_payment`: e' lui che decide quando l'ordine e' saldato. Quindi si
# prova li': un centesimo meno del dovuto lascia il conto aperto, il dovuto
# esatto lo chiude. Se il coperto si moltiplicasse per le righe, il primo
# pagamento non basterebbe piu' e la seconda meta' fallirebbe.
assert_sql_succeeds "il dovuto conta il coperto una volta sola per ordine" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, cover_charge_cents) values ('Prova coperto unico', 250)
    returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'K10', 4) returning id into v_table;
  perform set_config('em16.table', v_table::text, true);
end \$\$;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_staff uuid; v_item uuid; v_altro uuid; v_order uuid; v_lines bigint;
  v_sub uuid := gen_random_uuid(); v_before bigint; v_after bigint;
begin
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  select id into v_altro from menu_items where name <> 'Margherita' and not sold_out limit 1;
  perform submit_order(v_sub, current_setting('em16.table')::uuid, 2, v_staff,
    jsonb_build_array(
      jsonb_build_object('menu_item_id',v_item,'quantity',1,'variants','[]'::jsonb,'course',1),
      jsonb_build_object('menu_item_id',v_altro,'quantity',3,'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents::bigint*quantity) into v_lines from order_lines where order_id=v_order;

  -- Due coperti a 2,50 = 5,00: un centesimo meno del dovuto non salda.
  perform record_payment(v_order,'contanti', (v_lines + 499)::int, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'aperto' then
    raise exception 'ordine chiuso sotto il dovuto: il coperto non e stato contato'; end if;

  -- ...e il centesimo che manca lo chiude. Se il coperto fosse moltiplicato per
  -- le 2 righe (10,00 invece di 5,00) l'ordine resterebbe aperto.
  perform record_payment(v_order,'contanti', 1, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'chiuso' then
    raise exception 'ordine non chiuso a saldo: coperto contato piu volte'; end if;
end
\$\$;
rollback;"

# --- Buoni pasto (00023) ----------------------------------------------------
assert_sql_succeeds "un buono pasto e' un metodo di pagamento valido" "
begin;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'buono_pasto', 800);
end \$\$;
rollback;"

assert_sql_fails_with 23514 "un metodo inventato resta rifiutato" "
begin;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'bitcoin', 800);
end \$\$;
rollback;"

# I buoni sono denaro che entra: l'incasso di giornata li conta come gli altri.
assert 800 "i buoni pasto entrano nell'incasso di giornata" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'buono_pasto', 800);
end \$\$;
select revenue_today();
rollback;"

echo "PAYMENTS DB OK"
