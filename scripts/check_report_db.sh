#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness dei numeri del titolare: `report_day` (00030 + 00035) e
# `report_range` (00035). Ogni asserzione gira in una transazione annullata e
# lavora su una giornata lontana nel passato, cosi' i conti delle altre suite
# (che chiudono ordini oggi) non entrano nelle somme.
source "$(dirname "$0")/db_assert.sh"

# Una sera del 2001 e la stessa sera della settimana prima, da proprietario.
#   * sera: un conto di Mario (2 coperti a 2,00, due Bruschette a 6,50, sconto
#     1,00, mancia 0,50) pagato 10,00 contanti + 5,00 POS, e un conto di banco
#     senza cameriere (un Caffe') pagato in buoni pasto; piu' un reso da 3,00.
#   * settimana prima: un conto di Anna, un Caffe' in contanti.
prepara_serate() {
  cat <<'SQL'
do $$
declare
  v_room uuid; v_table uuid; v_o1 uuid; v_o2 uuid; v_o3 uuid; v_doc uuid; v_sub uuid;
  v_sera timestamptz := '2001-03-10 21:15:00 Europe/Rome';
  v_prima timestamptz := '2001-03-03 20:10:00 Europe/Rome';
begin
  insert into rooms (name) values ('Sala report') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'REPORT', 4) returning id into v_table;

  insert into orders (table_id, channel, covers, waiter_id, status, opened_at, closed_at,
                      cover_charge_cents, discount_cents, tip_cents)
  values (v_table, 'sala', 2, (select id from staff where name = 'Mario'), 'aperto',
          v_sera - interval '1 hour', null, 200, 100, 50)
  returning id into v_o1;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_o1)
    returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, quantity, created_at)
  values (v_sub, v_o1, (select id from menu_items where name = 'Bruschetta'),
          'x', 0, 'x', 2, v_sera - interval '50 minutes');
  insert into payments (order_id, method, amount_cents, created_at)
  values (v_o1, 'contanti', 1000, v_sera), (v_o1, 'pos', 500, v_sera);

  insert into orders (table_id, channel, covers, status, opened_at, closed_at)
  values (null, 'asporto', 1, 'aperto', v_sera - interval '10 minutes', null)
  returning id into v_o2;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_o2)
    returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, quantity, created_at)
  values (v_sub, v_o2, (select id from menu_items where name = 'Caffè'),
          'x', 0, 'x', 1, v_sera - interval '10 minutes');
  insert into payments (order_id, method, amount_cents, created_at)
  values (v_o2, 'buono_pasto', 120, v_sera);
  -- Il reso chiede lo scontrino che storna; lo scontrino non pesa sulle somme.
  insert into fiscal_documents (kind, order_id, total_cents, created_at, doc_date)
  values ('scontrino', v_o1, 1600, v_sera, '2001-03-10') returning id into v_doc;
  insert into fiscal_documents (kind, parent_document_id, total_cents, created_at, doc_date)
  values ('reso', v_doc, 300, v_sera, '2001-03-10');

  -- Le righe si aggiungono solo a un conto aperto: si chiude dopo.
  update orders set status = 'chiuso', closed_at = v_sera where id in (v_o1, v_o2);

  insert into orders (table_id, channel, covers, waiter_id, status, opened_at, closed_at)
  values (v_table, 'sala', 1, (select id from staff where name = 'Anna'), 'aperto',
          v_prima - interval '30 minutes', null)
  returning id into v_o3;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_o3)
    returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, quantity, created_at)
  values (v_sub, v_o3, (select id from menu_items where name = 'Caffè'),
          'x', 0, 'x', 1, v_prima - interval '30 minutes');
  insert into payments (order_id, method, amount_cents, created_at)
  values (v_o3, 'contanti', 120, v_prima);

  update orders set status = 'chiuso', closed_at = v_prima where id = v_o3;
end $$;
SQL
}

come() {
  cat <<SQL
set local "request.jwt.claims" = '{"app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}

giornata() {
  cat <<SQL
begin;
$(prepara_serate)
$(come cassa)
select $1 from (select report_day('2001-03-10') as r) x;
rollback;
SQL
}

# 1. LA GIORNATA -------------------------------------------------------------
# Venduto: Mario 2*650 + 2*200 - 100 = 1600; banco 120. Totale 1720.
# Incassato: 1000 + 500 + 120 - 300 di reso = 1320.
assert 1720 "venduto della serata, al netto dello sconto" "$(giornata "r->>'venduto_cents'")"
assert 1320 "incassato della serata, meno il reso" "$(giornata "r->>'incassato_cents'")"
assert 860 "scontrino medio" "$(giornata "r->>'scontrino_medio_cents'")"
assert 100 "sconti" "$(giornata "r->>'sconti_cents'")"
assert 50 "mance" "$(giornata "r->>'mance_cents'")"
assert 300 "resi" "$(giornata "r->>'resi_cents'")"

# 2. LA RESA PER CAMERIERE ---------------------------------------------------
assert "Mario|2|1600" "il primo cameriere e' chi ha venduto di piu'" \
  "$(giornata "(r->'camerieri'->0->>'nome') || '|' || (r->'camerieri'->0->>'coperti') || '|' || (r->'camerieri'->0->>'venduto_cents')")"
assert "t" "il conto senza cameriere resta, con nome nullo" \
  "$(giornata "(r->'camerieri'->1->'nome') = 'null'::jsonb and (r->'camerieri'->1->>'venduto_cents')::int = 120")"

# 3. IL CONFRONTO ------------------------------------------------------------
assert "2001-03-03|120|1" "la settimana prima e' lo stesso giorno, sette giorni prima" \
  "$(giornata "(r->'settimana_prima'->>'giornata') || '|' || (r->'settimana_prima'->>'venduto_cents') || '|' || (r->'settimana_prima'->>'conti')")"
assert t "senza attivita' la settimana prima, il confronto e' nullo e non zero" "
begin;
$(prepara_serate)
$(come cassa)
select report_day('2001-03-03')->'settimana_prima' = 'null'::jsonb;
rollback;"

# 4. IL PERIODO --------------------------------------------------------------
assert "2|2001-03-03|2001-03-10" "il periodo ha una riga per giornata con attivita'" "
begin;
$(prepara_serate)
$(come admin)
select jsonb_array_length(r) || '|' || (r->0->>'giornata') || '|' || (r->1->>'giornata')
  from (select report_range('2001-03-01', '2001-03-31') as r) x;
rollback;"

assert "contanti=1000,pos=500,buono_pasto=120|300" "il periodo divide l'incasso per metodo e porta i resi" "
begin;
$(prepara_serate)
$(come admin)
select (select string_agg((m->>'metodo') || '=' || (m->>'totale_cents'), ',')
          from jsonb_array_elements(d->'per_metodo') m) || '|' || (d->>'resi_cents')
  from (select report_range('2001-03-01', '2001-03-31')->1 as d) x;
rollback;"

assert "[]" "un periodo senza attivita' e' vuoto, non un errore" "
begin;
$(come cassa)
select report_range('1990-01-01', '1990-01-31');
rollback;"

assert_sql_fails_with 22023 "un periodo al contrario si rifiuta" "
begin;
$(come admin)
select report_range('2001-03-31', '2001-03-01');
rollback;"

assert_sql_fails_with 22023 "un periodo oltre l'anno si rifiuta" "
begin;
$(come admin)
select report_range('2000-01-01', '2001-03-01');
rollback;"

# 5. IL CONFINE --------------------------------------------------------------
assert_sql_fails_with 42501 "la sala non legge la giornata" "
begin;
$(come sala)
select report_day('2001-03-10');
rollback;"

assert_sql_fails_with 42501 "la sala non legge il periodo" "
begin;
$(come sala)
select report_range('2001-03-01', '2001-03-31');
rollback;"

assert f "anon non esegue report_range" \
  "select has_function_privilege('anon','report_range(date,date)','execute')"
assert f "anon non legge order_sales" \
  "select has_table_privilege('anon','order_sales','select')"
assert f "authenticated non scrive order_sales" \
  "select has_table_privilege('authenticated','order_sales','insert')"

echo "OK: report del titolare"
