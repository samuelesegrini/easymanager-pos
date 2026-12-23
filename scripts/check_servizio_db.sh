#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della 1.1 (migrazione 00054): tavolo da pulire, durate, lista
# d'attesa, scheda del cliente, foglio del servizio.
source "$(dirname "$0")/db_assert.sh"

come() {
  cat <<SQL
set local "request.jwt.claims" = '{"app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}
fai() { printf 'do $f$ begin perform %s; end $f$;\n' "$1"; }

# Una sala nuova con tre tavoli (T2, T4, T6) e le altre fuori dai piedi: i
# tavoli del seed hanno due posti in meno di chiunque, cosi' non si propongono.
sala() {
  cat <<'SQL'
update rooms set is_counter = true;
do $$
declare v_room uuid; v_id uuid; v_posti int;
begin
  insert into rooms (name) values ('Sala 1.1') returning id into v_room;
  perform set_config('em54.room', v_room::text, true);
  foreach v_posti in array array[2, 4, 6] loop
    insert into tables (room_id, name, seats) values (v_room, 'T' || v_posti, v_posti)
      returning id into v_id;
    perform set_config('em54.t' || v_posti, v_id::text, true);
  end loop;
end $$;
SQL
}
T2="current_setting('em54.t2')::uuid"
T4="current_setting('em54.t4')::uuid"
T6="current_setting('em54.t6')::uuid"
SALA="current_setting('em54.room')::uuid"

# Un conto aperto da $3 minuti sul tavolo $1 per $2 coperti; id in em54.ord.
conto() {
  cat <<SQL
do \$f\$ declare v uuid; begin
  insert into orders (table_id, covers, opened_at) values ($1, $2, now() - interval '$3 minutes')
    returning id into v;
  perform set_config('em54.ord', v::text, true);
end \$f\$;
SQL
}
ORD="current_setting('em54.ord')::uuid"
chiudi="update orders set status = 'chiuso', closed_at = now() where id = $ORD;"
aspetta() {
  fai "join_waitlist('00000000-0000-0000-0000-0000000000$1', '$2', $3, null, null)"
}
W1="'00000000-0000-0000-0000-000000000001'"

# 1. DA PULIRE ---------------------------------------------------------------

assert "t" "un conto chiuso lascia il tavolo da pulire" "
begin; $(sala) $(conto "$T2" 2 60) $chiudi $(come sala)
select cleaning_since is not null from table_status where table_id = $T2; rollback;"

assert "t" "chi sparecchia lo segna, e torna libero" "
begin; $(sala) $(conto "$T2" 2 60) $chiudi $(come sala) $(fai "mark_table_clean($T2)")
select cleaning_since is null from table_status where table_id = $T2; rollback;"

assert "t|t" "riaprire il tavolo lo toglie dai tavoli da pulire" "
begin; $(sala) $(conto "$T2" 2 60) $chiudi $(conto "$T2" 2 0)
select v.cleaning_since is null, t.cleaning_since is null
  from table_status v join tables t on t.id = v.table_id where v.table_id = $T2; rollback;"

assert "t" "dopo un'ora la mappa se ne dimentica da sola" "
begin; $(sala) update tables set cleaning_since = now() - interval '61 minutes' where id = $T2;
select cleaning_since is null from table_status where table_id = $T2; rollback;"

assert "t" "un conto annullato non sporca il tavolo" "
begin; $(sala) $(conto "$T2" 2 60) update orders set status = 'annullato' where id = $ORD;
select cleaning_since is null from tables where id = $T2; rollback;"

assert "t|t" "chi cambia tavolo lascia da pulire quello di prima" "
begin; $(sala) $(conto "$T2" 2 20) update orders set table_id = $T4 where id = $ORD;
select (select cleaning_since is not null from tables where id = $T2),
       (select cleaning_since is null from tables where id = $T4); rollback;"

assert "t" "il banco non si sparecchia" "
begin; $(sala) update rooms set is_counter = true where id = $SALA;
$(conto "$T2" 1 5) $chiudi select cleaning_since is null from tables where id = $T2; rollback;"

assert_sql_fails_with 42501 "la cucina non segna i tavoli" "
begin; $(sala) $(come kds) $(fai "mark_table_clean($T2)") rollback;"

# 2. LE DURATE ---------------------------------------------------------------

# $1 conti chiusi da due coperti sul T2, durati $2 minuti l'uno.
storico() {
  echo "delete from payments; update orders set status = 'annullato' where status = 'chiuso';
  insert into orders (table_id, covers, status, opened_at, closed_at)
  select $T2, 2, 'chiuso', now() - interval '3 days', now() - interval '3 days' + interval '$2 minutes'
    from generate_series(1, $1);"
}

assert "120|0|f" "senza storico valgono le due ore di sempre" "
begin; $(sala) $(storico 0 60) $(come cassa)
select minutes, samples, manual from stay_estimates() where min_covers = 1 and room_id is null; rollback;"

assert "120|19|f" "diciannove conti non bastano" "
begin; $(sala) $(storico 19 70) $(come cassa)
select minutes, samples, manual from stay_estimates() where min_covers = 1 and room_id is null; rollback;"

assert "75|20|f" "venti conti si', arrotondati al quarto d'ora" "
begin; $(sala) $(storico 20 70) $(come cassa)
select minutes, samples, manual from stay_estimates() where min_covers = 1 and room_id is null; rollback;"

assert "75" "e la sala ha la sua durata" "
begin; $(sala) $(storico 20 70) $(come cassa)
select minutes from stay_estimates() where min_covers = 1 and room_id = $SALA; rollback;"

assert "120|0" "un conto dimenticato aperto non fa media" "
begin; $(sala) $(storico 20 700) $(come cassa)
select minutes, samples from stay_estimates() where min_covers = 1 and room_id is null; rollback;"

assert "1|100|t" "la durata scritta dal locale vince, anche su quella della sala" "
begin; $(sala) $(storico 20 70) $(come admin) $(fai "set_stay(1, 100)")
select count(*), max(minutes), bool_and(manual) from stay_estimates() where min_covers = 1; rollback;"

assert "75" "tolta, torna quella misurata" "
begin; $(sala) $(storico 20 70) $(come admin) $(fai "set_stay(1, 100)") $(fai "set_stay(1, null)")
select minutes from stay_estimates() where min_covers = 1 and room_id is null; rollback;"

assert_sql_fails_with 42501 "la cassa non cambia le durate" "
begin; $(come cassa) $(fai "set_stay(1, 90)") rollback;"
assert_sql_fails_with 23514 "una durata di cinque minuti non e' una durata" "
begin; $(come admin) $(fai "set_stay(1, 5)") rollback;"

# 3. LA LISTA D'ATTESA -------------------------------------------------------

assert "T4|t|f" "si propone il piu' piccolo che basta" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 3)
select table_name, table_free, needs_cleaning from waitlist(); rollback;"

assert "Rossi:T2,Bianchi:T4,Verdi:T6,Neri:-" "un tavolo a testa, in ordine d'arrivo" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 2) $(aspetta 02 Bianchi 2) $(aspetta 03 Verdi 2) $(aspetta 04 Neri 2)
select string_agg(name || ':' || coalesce(table_name, '-'), ',') from waitlist(); rollback;"

assert "1" "la stessa richiesta rimandata non mette in coda due volte" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 2) $(aspetta 01 Rossi 2)
select count(*) from waitlist(); rollback;"

assert "T4|f" "a tavoli pieni si propone quello che si libera prima" "
begin; $(sala) $(storico 0 60) $(conto "$T2" 2 10) $(conto "$T4" 4 100) $(conto "$T6" 6 5) $(come sala)
$(aspetta 01 Rossi 2)
select table_name, table_free from waitlist() where free_at between now() + interval '19 minutes' and now() + interval '21 minutes'; rollback;"

assert "T6" "un tavolo che ha chiesto il conto passa davanti" "
begin; $(sala) $(storico 0 60) $(conto "$T2" 2 10) $(conto "$T4" 4 60) $(conto "$T6" 6 5)
update orders set bill_requested_at = now() where id = $ORD; $(come sala) $(aspetta 01 Rossi 2)
select table_name from waitlist(); rollback;"

assert "T4|f" "un tavolo pulito viene prima di uno da pulire" "
begin; $(sala) update tables set cleaning_since = now() where id = $T2; $(come sala) $(aspetta 01 Rossi 2)
select table_name, needs_cleaning from waitlist(); rollback;"

prenota() {
  echo "insert into reservations (customer_name, starts_at, ends_at, covers, table_id)
    values ('Prenotato', now() + interval '$2', now() + interval '$2' + interval '2 hours', 2, $1);"
}
assert "T4" "un tavolo prenotato fra un'ora non si da' via" "
begin; $(sala) $(prenota "$T2" '1 hour') $(come sala) $(aspetta 01 Rossi 2)
select table_name from waitlist(); rollback;"
assert "T2" "uno prenotato fra quattro ore si'" "
begin; $(sala) $(storico 0 60) $(prenota "$T2" '4 hours') $(come sala) $(aspetta 01 Rossi 2)
select table_name from waitlist(); rollback;"

assert "f" "nessun tavolo basta: si resta in lista senza proposta" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 9)
select table_free from waitlist() where table_id is null; rollback;"

assert "0|3|T4" "seduti: fuori dalla lista e conto aperto con i loro coperti" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 3) $(fai "seat_waitlist($W1, $T4, null)")
select (select count(*) from waitlist()), covers, name from table_status where table_id = $T4; rollback;"

assert "t" "rimandata, restituisce lo stesso conto" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 3)
select seat_waitlist($W1, $T4, null) = seat_waitlist($W1, $T4, null); rollback;"

assert_sql_fails_with EMOCC "due gruppi non finiscono sullo stesso conto" "
begin; $(sala) $(conto "$T4" 4 30) $(come sala) $(aspetta 01 Rossi 3)
$(fai "seat_waitlist($W1, $T4, null)") rollback;"

assert_sql_fails_with 23503 "chi ha rinunciato non si siede" "
begin; $(sala) $(come sala) $(aspetta 01 Rossi 3) $(fai "leave_waitlist($W1)")
$(fai "seat_waitlist($W1, $T4, null)") rollback;"

assert_sql_fails_with 42501 "la lista non si legge dalla tabella" "
begin; $(come admin) select * from waitlist_entries; rollback;"
assert_sql_fails_with 42501 "ne' dalla cucina" "begin; $(come kds) select * from waitlist(); rollback;"

# 4. LA SCHEDA DEL CLIENTE ---------------------------------------------------

CLI="current_setting('em54.cli')::uuid"
# Un turno del titolare sulla postazione, e un cliente con una cena alle spalle.
cliente() {
  cat <<SQL
$(sala)
do \$f\$ declare v uuid; v_ord uuid; v_sub uuid := gen_random_uuid(); begin
  insert into customers (name, contact) values ('Ada', '3331112223') returning id into v;
  perform set_config('em54.cli', v::text, true);
  insert into orders (table_id, covers, opened_at) values ($T2, 2, now() - interval '9 days')
    returning id into v_ord;
  insert into order_submissions (id, order_id) values (v_sub, v_ord);
  insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
    values (v_sub, v_ord, (select id from menu_items where name = 'Caffè'), 'x', 0, 'x', 2);
  update orders set status = 'chiuso', closed_at = opened_at + interval '1 hour' where id = v_ord;
  insert into payments (order_id, method, amount_cents) values (v_ord, 'contanti', 4200);
  insert into reservations (customer_name, phone, starts_at, ends_at, covers, status, order_id)
    values ('Ada', '+39 333 1112223', now() - interval '9 days', now() - interval '9 days' + interval '2 hours', 2, 'arrivata', v_ord),
           ('Ada', '+39 333 1112223', now() - interval '20 days', now() - interval '20 days' + interval '2 hours', 2, 'no_show', null);
end \$f\$;
SQL
}
# La persona al lavoro serve per scrivere: si finge il turno come fa la 0.7.
turno() {
  cat <<SQL
create or replace function current_staff_id() returns uuid language sql stable
  as 'select id from staff order by name limit 1';
create or replace function has_permission(p_permission text) returns boolean language sql stable as 'select true';
set local "request.jwt.claims" = '{"sub":"00000000-0000-0000-0000-0000000000aa","app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}

assert "1|4200|1|{Caffè}" "visite, speso, assenze e piatti preferiti dai conti veri" "
begin; $(cliente) $(come sala)
select visits, spent_cents, no_shows, favourites from customer_card($CLI); rollback;"

assert "vicino alla finestra|{abituale}|noci|t" "la scheda si scrive e si rilegge" "
begin; $(cliente) $(turno cassa)
$(fai "save_customer_profile($CLI, ' vicino alla finestra ', array['abituale', ' abituale', ''], 'noci', true)")
select note, tags, allergies, allergies_consent_at is not null from customer_card($CLI); rollback;"

assert_sql_fails_with EMCON "niente allergie senza consenso" "
begin; $(cliente) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', false)") rollback;"

assert_sql_fails_with EMCON "e un testo nuovo vuole un consenso nuovo" "
begin; $(cliente) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', true)")
$(fai "save_customer_profile($CLI, null, '{}', 'noci e sesamo', false)") rollback;"

assert "noci|t" "cambiare la nota non richiede il consenso di nuovo" "
begin; $(cliente) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', true)")
$(fai "save_customer_profile($CLI, 'nota', '{}', 'noci', false)")
select allergies, allergies_consent_at is not null from customer_card($CLI); rollback;"

assert "t|t" "tolte le allergie se ne va anche il consenso" "
begin; $(cliente) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', true)")
$(fai "save_customer_profile($CLI, null, '{}', ' ', false)")
select allergies is null, allergies_consent_at is null from customer_card($CLI); rollback;"

assert_sql_fails_with 42501 "la sala legge ma non scrive" "
begin; $(cliente) $(turno sala) $(fai "save_customer_profile($CLI, 'x', '{}', null, false)") rollback;"
assert_sql_fails_with 42501 "la cucina non legge le schede" "
begin; $(cliente) $(come kds) select * from customer_card($CLI); rollback;"
assert_sql_fails_with 42501 "e la tabella non si legge da nessuna postazione" "
begin; $(come admin) select * from customer_profiles; rollback;"

assert "noci|abituale" "la scheda sta nell'esportazione" "
begin; $(cliente) $(turno admin) $(fai "save_customer_profile($CLI, null, array['abituale'], 'noci', true)")
select e->'scheda'->>'allergie' || '|' || (e->'scheda'->'etichette'->>0) from (select export_customer($CLI)::jsonb e) x; rollback;"

assert "0" "e se ne va con la cancellazione" "
begin; $(cliente) $(turno admin) $(fai "save_customer_profile($CLI, 'x', '{}', 'noci', true)")
$(fai "erase_customer($CLI)") reset role;
select count(*) from customer_profiles where customer_id = $CLI; rollback;"

assert "0" "un cliente cancellato non ha piu' una scheda da leggere" "
begin; $(cliente) $(turno admin) $(fai "erase_customer($CLI)")
select count(*) from customer_card($CLI); rollback;"

# 5. IL FOGLIO E CHI E' SEDUTO -----------------------------------------------

stasera() {
  echo "insert into reservations (customer_name, phone, starts_at, ends_at, covers, table_id, note, customer_id)
    values ('Ada', null, now() + interval '1 hour', now() + interval '3 hours', 2, $T4, 'torta', $CLI);
    insert into reservations (customer_name, starts_at, ends_at, covers, status)
    values ('Assente', now() + interval '1 hour', now() + interval '3 hours', 2, 'no_show');"
}
assert "Ada|T4|torta|noci|1" "il foglio dice chi arriva, dove, e le sue allergie" "
begin; $(cliente) $(stasera) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', true)")
select customer_name, table_name, note, allergies, visits
  from service_sheet(now(), now() + interval '5 hours') where table_name = 'T4' or customer_name = 'Assente'; rollback;"

assert "Ada|torta|noci" "seduta la prenotazione, la comanda sa chi e'" "
begin; $(cliente) $(stasera) $(turno cassa) $(fai "save_customer_profile($CLI, null, '{}', 'noci', true)")
do \$f\$ begin perform set_config('em54.ord', seat_reservation(id, null)::text, true)
  from reservations where note = 'torta'; end \$f\$;
select customer_name, note, allergies from order_guest($ORD); rollback;"

echo "Servizio 1.1 DB: ok"
