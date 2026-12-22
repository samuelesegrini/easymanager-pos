#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness delle migrazioni 00040-00044: la cassa che quadra. Conto chiuso dalla
# sala, carta dall'esito incerto, preconto, vendite senza RT, corrispettivi per
# aliquota e prima nota.
#
# La postazione ha un `sub` nel JWT: e' cio' che accende turno e permessi.
source "$(dirname "$0")/db_assert.sh"

POSTAZIONE="00000000-0000-4000-8000-0000000000d5"

come() {
  cat <<SQL
set local "request.jwt.claims" = '{"sub":"${2:-$POSTAZIONE}","app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}
fai() { printf 'do $f$ begin perform %s; end $f$;\n' "$1"; }
entra() { fai "verify_pin((select id from staff where name = '$1'), '$2')"; }

# Un tavolo da 2 coperti (2,00 l'uno) con due Bruschette da 6,50: 17,00.
scena() {
  cat <<'SQL'
do $$
declare v_room uuid; v_t uuid; v_order uuid; v_sub uuid; v_line uuid;
begin
  -- Il database di sviluppo puo' avere una cassa o una carta lasciate aperte.
  update cash_sessions set closed_at = now(), expected_cash_cents = 0, counted_cash_cents = 0
   where closed_at is null;
  update pos_attempts set status = 'non_pagato', closed_at = now()
   where status in ('in_corso', 'incerto');
  insert into rooms (name, cover_charge_cents) values ('Sala 05', 200) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'T05', 4) returning id into v_t;
  insert into orders (table_id, covers, cover_charge_cents) values (v_t, 2, 200) returning id into v_order;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_order) returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
    values (v_sub, v_order, (select id from menu_items where name = 'Bruschetta'), 'x', 0, 'x', 2)
    returning id into v_line;
  perform set_config('em05.order', v_order::text, true), set_config('em05.table', v_t::text, true),
          set_config('em05.sub', v_sub::text, true), set_config('em05.line', v_line::text, true);
end $$;
SQL
}
O="current_setting('em05.order')::uuid"
A1="'00000000-0000-4000-8000-0000000005a1'::uuid"
A2="'00000000-0000-4000-8000-0000000005a2'::uuid"
inizio() { echo "begin; $(scena) $(come "$1") $(entra "$2" "$3")"; }
begin_pos() { fai "begin_pos_attempt($1, $O, $2, '${3:-pos-1}', null)"; }
close_pos() { fai "close_pos_attempt($1, '$2', $3, $4, null, null)"; }

echo "-- il conto dal tavolo (00040)"
assert "chiuso" "il cameriere con il permesso di cassa chiude il conto dalla sala" "
$(inizio sala Anna 2222)
$(fai "record_payment($O, 'pos', 1700, 'x', null, null, null)")
$(fai "stamp_fiscal_document($O, '0001-0001')")
select status from orders where id = $O; rollback;"
assert_sql_fails_with 42501 "senza il permesso di cassa la sala non incassa" "
$(inizio sala Mario 1111)
$(fai "record_payment($O, 'pos', 1700, 'x', null, null, null)") rollback;"
assert_sql_fails_with 42501 "senza turno la sala non incassa" "
begin; $(scena) $(come sala) $(fai "record_payment($O, 'contanti', 1700, null, null, null, null)") rollback;"
assert_sql_fails_with 42501 "senza turno la sala non timbra" "
begin; $(scena) $(come sala) $(fai "stamp_fiscal_document($O, 'x')") rollback;"
assert_sql_fails_with 42501 "la sala non fa resi" "
$(inizio sala Anna 2222)
$(fai "record_fiscal_document('reso', $O, null, '1', 100, null, null, null, null)") rollback;"
assert_sql_fails_with 42501 "la cucina non incassa" "
$(inizio kds Anna 2222) $(fai "record_payment($O, 'contanti', 1700, null, null, null, null)") rollback;"

echo "-- la carta dall'esito incerto (00041)"
assert "approvato|chiuso|1700|STAN 1" "l'approvazione chiude il tentativo e registra l'incasso insieme" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" approvato "'STAN 1'" null)
select a.status, o.status, p.amount_cents, p.pos_reference from pos_attempts a
  join orders o on o.id = a.order_id join payments p on p.id = a.payment_id where a.id = $A1; rollback;"
assert "1" "chiudere due volte lo stesso tentativo registra un incasso solo" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700)
$(close_pos "$A1" approvato "'STAN 1'" null) $(close_pos "$A1" approvato "'STAN 1'" null)
select count(*) from payments where order_id = $O; rollback;"
assert "aperto|0" "un rifiuto non incassa niente" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" negato null "'fondi'")
select status, (select count(*) from payments where order_id = $O) from orders where id = $O; rollback;"
assert_sql_fails_with 55006 "con un esito incerto non si riprova sullo stesso conto" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" incerto null "'timeout'")
$(begin_pos "$A2" 1700 pos-2) rollback;"
assert_sql_fails_with 55006 "ne' un altro conto usa quel terminale" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" incerto null null)
reset role; $(scena | sed "s/T05/T05b/; s/update pos_attempts.*/perform 1;/; s/^   where status in.*//") $(come cassa)
$(begin_pos "$A2" 1700) rollback;"
assert_sql_fails_with 55006 "ne' si prende il contante da un'altra cassa" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700)
$(fai "record_payment($O, 'contanti', 1700, null, null, null, null)") rollback;"
assert_sql_fails_with 55006 "ne' si sconta il conto" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(fai "apply_order_discount($O, 100, null, 'x')") rollback;"
assert_sql_fails_with 55006 "ne' si storna una riga" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700)
$(fai "void_order_line(current_setting('em05.line')::uuid, 1, 'x')") rollback;"
assert_sql_fails_with 55006 "ne' si annulla il conto" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(fai "cancel_order($O)") rollback;"
assert "non_pagato|aperto|pos_verificato" "verificato che non ha pagato, il conto torna libero e resta scritto" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" incerto null null)
$(close_pos "$A1" non_pagato null "'visto sul terminale'") $(begin_pos "$A2" 1700)
reset role;
select a.status, o.status, (select action from action_log where order_id = $O order by id desc limit 1)
  from pos_attempts a join orders o on o.id = a.order_id where a.id = $A1; rollback;"
assert "approvato|1" "l'approvazione arrivata tardi vince sul «non pagato»" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" incerto null null)
$(close_pos "$A1" non_pagato null null) $(close_pos "$A1" approvato "'STAN 9'" null)
select status, (select count(*) from payments where order_id = $O) from pos_attempts where id = $A1; rollback;"
assert_sql_fails_with 23514 "un pagamento di cui si sa l'approvazione non diventa un rifiuto" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1700) $(close_pos "$A1" incerto "'STAN 1'" null)
$(close_pos "$A1" negato null null) rollback;"
assert_sql_fails_with 23505 "la stessa operazione del POS non paga due conti" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 500) $(close_pos "$A1" approvato "'STAN 1'" null)
$(begin_pos "$A2" 500) $(close_pos "$A2" approvato "'STAN 1'" null) rollback;"
assert_sql_fails_with 23514 "al terminale non si manda piu' del residuo" "
$(inizio cassa Anna 2222) $(begin_pos "$A1" 1701) rollback;"
assert_sql_fails_with 42501 "i tentativi non si scrivono a mano" "
$(inizio admin Titolare 9999)
insert into pos_attempts (id, order_id, amount_cents, terminal) values ($A1, $O, 1, 'x'); rollback;"

echo "-- il preconto (00042)"
assert "t|0|aperto" "il preconto segna il tavolo e non e' un documento" "
$(inizio sala Mario 1111) $(fai "request_bill($O)")
select bill_requested_at is not null, (select count(*) from fiscal_documents where order_id = $O),
       (select status from orders where id = $O)
  from table_status where table_id = current_setting('em05.table')::uuid; rollback;"
assert "t" "un piatto aggiunto dopo spegne «conto chiesto»" "
$(inizio sala Mario 1111) $(fai "request_bill($O)") reset role;
insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
  values (current_setting('em05.sub')::uuid, $O, (select id from menu_items where name = 'Spritz'), 'x', 0, 'x', 1);
select bill_requested_at is null from orders where id = $O; rollback;"
assert_sql_fails_with 42501 "il nome del locale lo cambia il titolare" "
$(inizio cassa Anna 2222) insert into venue_settings (id) values (true); rollback;"
assert "" "dalla cassa l'aggiornamento non tocca niente" "
$(inizio cassa Anna 2222) update venue_settings set name = 'X'; select name from venue_settings where name = 'X'; rollback;"
assert_sql_fails_with 23514 "una RT non stampa preconti" "
begin; insert into devices (name, kind, driver, host, prints_bill) values ('x','fiscal_register','x','x',true); rollback;"

echo "-- senza RT (00043)"
IVA="'[{\"aliquota\":10.0,\"lordo_cents\":1700}]'::jsonb"
emergenza() { fai "record_fiscal_document('emergenza', $O, null, null, 1700, null, 'RT spenta', null, null, $IVA)"; }
paga() { fai "record_payment($O, 'contanti', 1700, null, null, null, null)"; }
assert "emergenza|1" "un conto pagato si chiude da regolarizzare, una volta sola" "
$(inizio cassa Anna 2222) $(paga) $(emergenza) $(emergenza)
select max(kind), count(*) from fiscal_documents where order_id = $O; rollback;"
assert_sql_fails_with 23514 "un conto non pagato no" "$(inizio cassa Anna 2222) $(emergenza) rollback;"
assert_sql_fails_with 23514 "un conto con lo scontrino no" "
$(inizio cassa Anna 2222) $(paga)
$(fai "record_fiscal_document('scontrino', $O, null, '1', 1700, null, null, null, null, $IVA)") $(emergenza) rollback;"
assert_sql_fails_with 23514 "lo scomposto deve fare il totale" "
$(inizio cassa Anna 2222) $(paga)
$(fai "record_fiscal_document('scontrino', $O, null, '1', 1600, null, null, null, null, $IVA)") rollback;"
assert "PRT-9|f" "regolarizzato, porta il riferimento" "
$(inizio cassa Anna 2222) $(paga) $(emergenza)
$(fai "regularize_fiscal_document((select id from fiscal_documents where order_id = $O), 'PRT-9')")
select regularized_reference, regularized_at is null from fiscal_documents where order_id = $O; rollback;"
assert "1|0" "un conto pagato e mai battuto si ritrova, finche' non ha un documento" "
$(inizio cassa Anna 2222) $(paga)
do \$x\$ begin perform set_config('em05.n', (select count(*) from unfiscalized_orders(current_date - 1, current_date + 1)
  where order_id = $O)::text, true); end \$x\$;
$(emergenza)
select current_setting('em05.n'), (select count(*) from unfiscalized_orders(current_date - 1, current_date + 1)
  where order_id = $O); rollback;"
assert "10.0|1700|1700|1545" "i corrispettivi per aliquota contano l'emergenza e scorporano l'IVA" "
begin; delete from fiscal_documents; $(scena) $(come cassa) $(entra Anna 2222) $(paga) $(emergenza)
select r->>'aliquota', r->>'da_regolarizzare_cents', r->>'netto_cents', r->>'imponibile_cents'
  from jsonb_array_elements(vat_report(giornata_fiscale(), giornata_fiscale())) r; rollback;"
assert "10.0|1100|22.0|0" "i resi scalano dalla loro aliquota" "
begin; delete from fiscal_documents; $(scena) $(come cassa) $(entra Anna 2222) $(paga)
$(fai "record_fiscal_document('scontrino', $O, null, '1', 1900, null, null, null, null, '[{\"aliquota\":10.0,\"lordo_cents\":1700},{\"aliquota\":22.0,\"lordo_cents\":200}]')")
$(fai "record_fiscal_document('reso', $O, (select id from fiscal_documents where order_id = $O), '2', 800, null, null, null, null, '[{\"aliquota\":10.0,\"lordo_cents\":600},{\"aliquota\":22.0,\"lordo_cents\":200}]', 'contanti')")
select string_agg((r->>'aliquota') || '|' || (r->>'netto_cents'), '|' order by r->>'aliquota')
  from jsonb_array_elements(vat_report(giornata_fiscale(), giornata_fiscale())) r; rollback;"
assert_sql_fails_with 42501 "la sala non legge i corrispettivi" "
$(inizio sala Anna 2222) select vat_report(current_date, current_date); rollback;"

echo "-- la prima nota (00044)"
apri() { fai "open_cash_session(10000)"; }
assert "10900" "fondo, incassi, rimborsi, versamenti e prelievi fanno il contante atteso" "
$(inizio cassa Anna 2222) $(apri) $(paga)
$(fai "record_fiscal_document('scontrino', $O, null, '1', 1700, null, null, null, null, $IVA)")
$(fai "record_fiscal_document('reso', $O, (select id from fiscal_documents where order_id = $O), '2', 300, null, null, null, null, null, 'contanti')")
$(fai "record_cash_movement('prelievo', 1000, 'pane')") $(fai "record_cash_movement('versamento', 500, 'spiccioli')")
select cash_session_totals()->>'contante_atteso_cents'; rollback;"
assert "11700|11650|Anna|-50" "la quadratura congela atteso e contato, e dice chi ha contato" "
$(inizio cassa Anna 2222) $(apri) $(paga)
$(fai "close_cash_session((select id from cash_sessions where closed_at is null), 11650, 0, 1700, '12', null)")
reset role;
select c.expected_cash_cents, c.counted_cash_cents, s.name,
       (select detail->>'differenza_contante_cents' from action_log where action = 'cassa_chiusa' order by id desc limit 1)
  from cash_sessions c join staff s on s.id = c.closed_by
 order by c.opened_at desc limit 1; rollback;"
assert_sql_fails_with 23505 "una cassa alla volta" "$(inizio cassa Anna 2222) $(apri) $(apri) rollback;"
assert_sql_fails_with 23514 "a cassa chiusa niente movimenti" "
$(inizio cassa Anna 2222) $(fai "record_cash_movement('prelievo', 100, 'x')") rollback;"
assert_sql_fails_with 23514 "un prelievo vuole il motivo" "
$(inizio cassa Anna 2222) $(apri) $(fai "record_cash_movement('prelievo', 100, ' ')") rollback;"
assert_sql_fails_with 55006 "con una carta da verificare la cassa non si chiude" "
$(inizio cassa Anna 2222) $(apri) $(begin_pos "$A1" 1700)
$(fai "close_cash_session((select id from cash_sessions where closed_at is null), 0, 0, 0, null, null)") rollback;"
assert_sql_fails_with 42501 "la prima nota non si tiene dalla sala" "$(inizio sala Anna 2222) $(apri) rollback;"
assert_sql_fails_with 42501 "ne' senza il permesso di cassa" "$(inizio cassa Mario 1111) $(apri) rollback;"

echo "CASSA DB OK"
