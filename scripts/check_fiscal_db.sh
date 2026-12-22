#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00020_documenti_fiscali: il registro di cio' che la RT
# ha emesso, l'esito di trasmissione, e l'incasso di giornata rifatto sui
# pagamenti.
source "$(dirname "$0")/db_assert.sh"

# 1. IL REGISTRO --------------------------------------------------------------
assert_sql_fails_with 42501 "la sala non registra documenti fiscali" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select record_fiscal_document('scontrino', null, null, '0001', 1000,
                              'sconosciuto', null, null, null);
rollback;"

# La chiamata sta in un blocco a parte, non dentro la WHERE del select che poi
# legge la riga: lo snapshot della statement e' anteriore all'insert fatto dalla
# funzione, e quel select non troverebbe mai niente.
assert scontrino "la cassa registra uno scontrino" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform set_config('em20.doc', record_fiscal_document(
    'scontrino', null, null, '0001', 1000, 'ok', null, '<response/>', null)::text, true);
end \$\$;
select kind from fiscal_documents where id = current_setting('em20.doc')::uuid;
rollback;"

# Il titolare ha detto che il locale non emette fatture (2026-08-03): il tipo non
# esiste, non e' un caso dimenticato.
assert_sql_fails_with 23514 "un tipo di documento fuori elenco viene rifiutato" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('fattura', null, null, '0001', 1000,
                              'sconosciuto', null, null, null);
rollback;"

assert_sql_fails_with 23514 "un esito di trasmissione inventato viene rifiutato" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('scontrino', null, null, '0001', 1000,
                              'boh', null, null, null);
rollback;"

# Il punto di tutta la faccenda: chi non sa non dice 'ok'.
assert sconosciuto "senza esito il documento nasce sconosciuto, mai ok" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform set_config('em20.doc', record_fiscal_document(
    'scontrino', null, null, '0002', 1000, null, null, null, null)::text, true);
end \$\$;
select transmission_status from fiscal_documents where id = current_setting('em20.doc')::uuid;
rollback;"

assert t "un reso punta al documento che rettifica" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_padre uuid; v_reso uuid;
begin
  v_padre := record_fiscal_document('scontrino', null, null, '0003', 1000,
                                    'ok', null, null, null);
  v_reso := record_fiscal_document('reso', null, v_padre, '0004', 400,
                                   'ok', null, null, null);
  perform set_config('em20.reso', v_reso::text, true);
  perform set_config('em20.padre', v_padre::text, true);
end \$\$;
select parent_document_id = current_setting('em20.padre')::uuid
  from fiscal_documents where id = current_setting('em20.reso')::uuid;
rollback;"

assert "1|" "il registro ricorda quali voci sono state rese, e solo sui resi (00052)" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_padre uuid; v_reso uuid;
begin
  v_padre := record_fiscal_document('scontrino', null, null, '0003', 1000, 'ok', null, null, null,
                                    null, null, '[{\"id\":\"x\",\"quantity\":1}]');
  v_reso := record_fiscal_document('reso', null, v_padre, '0004', 400, 'ok', null, null, null,
                                   null, 'contanti', '[{\"id\":\"x\",\"quantity\":1}]');
  perform set_config('em52.reso', v_reso::text, true);
  perform set_config('em52.padre', v_padre::text, true);
end \$\$;
select r.refunded_items->0->>'quantity', p.refunded_items
  from fiscal_documents r, fiscal_documents p
 where r.id = current_setting('em52.reso')::uuid and p.id = current_setting('em52.padre')::uuid;
rollback;"

# Un reso senza originale non e' un reso, e' una vendita negativa.
assert_sql_fails_with 23514 "un reso senza documento originale viene rifiutato" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select record_fiscal_document('reso', null, null, '0005', 400, 'ok', null, null, null);
rollback;"

assert_sql_fails "il registro non si scrive con una insert diretta" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
insert into fiscal_documents (kind, doc_number, total_cents) values ('scontrino','X',1);
rollback;"

assert t "il registro si legge da ogni postazione: e' il titolare che deve guardarlo" "
select has_table_privilege('authenticated','fiscal_documents','select')"

# 2. LA VERIFICA DI TRASMISSIONE ----------------------------------------------
# Non si asserisce «ne timbra 2»: il database e' condiviso con gli altri test e
# con le suite d'integrazione, che di documenti ne lasciano di propri. Si
# asserisce il contratto vero — ne timbra esattamente quanti ne ha quel giorno —
# che vale con la tabella vuota come con la tabella piena.
assert_sql_succeeds "la verifica timbra tutti e soli i documenti di quella giornata" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_attesi int; v_timbrati int;
begin
  perform record_fiscal_document('scontrino', null, null, '0006', 1000, null, null, null, null);
  perform record_fiscal_document('scontrino', null, null, '0007', 2000, null, null, null, null);
  select count(*) into v_attesi from fiscal_documents where doc_date = giornata_fiscale();
  v_timbrati := set_transmission_status(giornata_fiscale(), 'errore', 'RT non collegata', '<x/>');
  if v_timbrati <> v_attesi then
    raise exception 'timbrati % documenti su % della giornata', v_timbrati, v_attesi;
  end if;
  if exists (select 1 from fiscal_documents
              where doc_date = giornata_fiscale() and transmission_status <> 'errore') then
    raise exception 'un documento della giornata e rimasto senza timbro';
  end if;
end \$\$;
rollback;"

assert errore "...e i documenti timbrati lo dicono" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_doc uuid;
begin
  v_doc := record_fiscal_document('scontrino', null, null, '0008', 1000, null, null, null, null);
  perform set_transmission_status(giornata_fiscale(), 'errore', 'RT non collegata', '<x/>');
  perform set_config('em20.doc', v_doc::text, true);
end \$\$;
select transmission_status from fiscal_documents where id = current_setting('em20.doc')::uuid;
rollback;"

assert_sql_succeeds "la verifica non tocca i documenti di un altro giorno" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_doc uuid;
begin
  v_doc := record_fiscal_document('scontrino', null, null, '0009', 1000, null, null, null, null);
  perform set_transmission_status(giornata_fiscale() - 1, 'ok', null, null);
  if (select transmission_status from fiscal_documents where id = v_doc) <> 'sconosciuto' then
    raise exception 'timbrato un documento di un altro giorno';
  end if;
end \$\$;
rollback;"

assert_sql_fails_with 42501 "la sala non timbra gli esiti di trasmissione" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select set_transmission_status(giornata_fiscale(), 'ok', null, null);
rollback;"

# 3. L'INCASSO DI GIORNATA ----------------------------------------------------
# La formula cambia: non piu' «le righe degli ordini chiusi oggi» ma «i pagamenti
# di oggi, meno i resi di oggi». Per un conto pagato per intero il numero e'
# identico a prima; per un sospeso (00021) e per un reso non lo e', ed e' li' che
# la vecchia formula mentiva.
#
# Nessun `now()` a costruire il dato e un fuso diverso a leggerlo: qui entrambi i
# lati passano da `p_tz`, quindi il confronto e' coerente a qualunque ora.
assert 1500 "l'incasso di oggi sono i pagamenti di oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'contanti', 1000);
  insert into payments (order_id, method, amount_cents) values (v_order, 'pos', 500);
end \$\$;
select revenue_today();
rollback;"

assert 600 "un reso di oggi si sottrae dall'incasso di oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents) values (v_order, 'contanti', 1000);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_padre uuid;
begin
  v_padre := record_fiscal_document('scontrino', null, null, 'S1', 1000, 'ok', null, null, null);
  perform record_fiscal_document('reso', null, v_padre, 'R1', 400, 'ok', null, null, null);
end \$\$;
reset role;
select revenue_today();
rollback;"

assert 0 "i pagamenti di ieri non contano oggi" "
begin;
delete from payments; delete from fiscal_documents;
do \$\$
declare v_order uuid;
begin
  insert into orders (table_id, channel, covers, status)
    values (null, 'asporto', 1, 'aperto') returning id into v_order;
  insert into payments (order_id, method, amount_cents, created_at)
    values (v_order, 'contanti', 1000, now() - interval '1 day');
end \$\$;
select revenue_today();
rollback;"

assert 0 "senza incassi l'incasso e' zero, non null" "
begin;
delete from payments; delete from fiscal_documents;
select revenue_today();
rollback;"

assert_sql_succeeds "il timbro fiscale raggiunge ogni pagamento del conto" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid;
  v_sub uuid := gen_random_uuid(); v_totale bigint;
  v_timbrati int; v_distinti int;
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  -- Il dovuto e' righe piu' coperto: senza il coperto lo stato aperto/chiuso
  -- dell'ordine dipenderebbe dal caso, e i due timbri qui sotto non sarebbero
  -- ripetibili.
  select coalesce(sum(unit_price_cents::bigint*quantity),0) into v_totale
    from order_lines where order_id=v_order;
  select v_totale + coalesce(covers::bigint*cover_charge_cents,0) into v_totale
    from orders where id=v_order;

  -- Conto in split: tre incassi, come un tavolo che divide. E' il caso normale,
  -- ed e' quello su cui il vecchio 'limit 1' timbrava una riga sola. Restano 50
  -- centesimi scoperti di proposito: il conto deve restare aperto per il
  -- secondo timbro.
  perform record_payment(v_order,'contanti',100,null,null,v_staff,null);
  perform record_payment(v_order,'pos',100,null,null,v_staff,null);
  perform record_payment(v_order,'contanti',(v_totale-250)::int,null,null,v_staff,null);

  perform stamp_fiscal_document(v_order,'DOC-1');

  select count(*) into v_timbrati from payments
   where order_id=v_order and fiscal_document='DOC-1';
  if v_timbrati <> 3 then
    raise exception 'timbrati % pagamenti su 3: la riconciliazione nasce corta', v_timbrati;
  end if;

  -- Un secondo documento (il saldo di un sospeso) non deve cancellare il primo:
  -- la vendita perderebbe il documento che l'aveva registrata.
  perform record_payment(v_order,'contanti',50,null,null,v_staff,null);
  perform stamp_fiscal_document(v_order,'DOC-2');
  select count(distinct fiscal_document) into v_distinti from payments
   where order_id=v_order;
  if v_distinti <> 2 then
    raise exception 'il secondo timbro ha sovrascritto il primo';
  end if;
  if (select count(*) from payments where order_id=v_order and fiscal_document='DOC-1') <> 3 then
    raise exception 'i pagamenti del primo documento hanno perso il timbro';
  end if;
end
\$\$;
rollback;"

echo "FISCAL DB OK"
