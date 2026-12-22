#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness delle migrazioni 00045-00048: varianti obbligatorie, portate che
# aspettano la chiamata, annulla al passe e disdetta di una prenotazione.
source "$(dirname "$0")/db_assert.sh"

POSTAZIONE="00000000-0000-4000-8000-0000000000e6"
come() {
  cat <<SQL
set local "request.jwt.claims" = '{"sub":"$POSTAZIONE","app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}
fai() { printf 'do $f$ begin perform %s; end $f$;\n' "$1"; }
entra() { fai "verify_pin((select id from staff where name = 'Mario'), '1111')"; }

# Un tavolo di sala, uno slot di banco e una Tagliata che vuole la cottura.
scena() {
  cat <<'SQL'
do $$
declare v_sala uuid; v_banco uuid; v_t uuid; v_b uuid; v_cat uuid; v_tagliata uuid; v_menu uuid; v_gruppo uuid;
begin
  insert into rooms (name) values ('Sala 06') returning id into v_sala;
  insert into rooms (name, is_counter) values ('Banco 06', true) returning id into v_banco;
  insert into tables (room_id, name, seats) values (v_sala, 'T06', 4) returning id into v_t;
  insert into tables (room_id, name, seats) values (v_banco, 'B06', 1) returning id into v_b;
  select id into v_cat from menu_categories limit 1;
  insert into menu_items (category_id, name, price_cents, department, variants, variant_groups)
    values (v_cat, 'Tagliata 06', 2000, 'cucina',
      '[{"name":"Al sangue","price_delta_cents":0,"group":"Cottura"},
        {"name":"Ben cotta","price_delta_cents":100,"group":"Cottura"},
        {"name":"Senza sale","price_delta_cents":0}]',
      '[{"name":"Cottura","min_choices":1,"max_choices":1}]') returning id into v_tagliata;
  insert into menu_items (category_id, name, price_cents, department)
    values (v_cat, 'Menu 06', 2500, 'cucina') returning id into v_menu;
  insert into combo_groups (menu_item_id, name) values (v_menu, 'Secondo') returning id into v_gruppo;
  insert into combo_options (group_id, menu_item_id, price_delta_cents) values (v_gruppo, v_tagliata, 300);
  perform set_config('em06.t', v_t::text, true), set_config('em06.b', v_b::text, true),
          set_config('em06.tagliata', v_tagliata::text, true), set_config('em06.menu', v_menu::text, true),
          set_config('em06.gruppo', v_gruppo::text, true);
end $$;
SQL
}
T="current_setting('em06.t')::uuid"
O="(select id from orders where table_id = $T and status = 'aperto')"

# Una riga di comanda: piatto del seed e portata.
riga() { echo "jsonb_build_object('menu_item_id', (select id from menu_items where name = '$1'), 'quantity', 1, 'course', $2)"; }
invia() {
  local tavolo="$1"; shift
  local IFS=,
  fai "submit_order(gen_random_uuid(), $tavolo, 2, null, jsonb_build_array($*))"
}
tagliata() { echo "jsonb_build_object('menu_item_id', current_setting('em06.tagliata'), 'quantity', 1, 'variants', '$1'::jsonb)"; }
menu() { echo "jsonb_build_object('menu_item_id', current_setting('em06.menu'), 'quantity', 1, 'choices', jsonb_build_array(jsonb_build_object('group_id', current_setting('em06.gruppo'), 'menu_item_id', current_setting('em06.tagliata')) || '$1'::jsonb))"; }
COTTA='[{"name":"Ben cotta","price_delta_cents":100}]'
inizio() { echo "begin; $(scena) $(come "${1:-sala}") $(entra)"; }
# Le righe del tavolo: piatto e «via» se e' partita, «aspetta» se no.
righe="select string_agg(item_name || ':' || case when held then 'aspetta' else 'via' end, ' ' order by course, item_name) from order_lines where order_id = $O"
servi() { echo "update order_lines set status = 'servita' where order_id = $O and not held;"; }

echo "-- varianti obbligatorie (00045)"
assert_sql_fails_with 23514 "la tagliata senza cottura non parte" "
$(inizio) $(invia "$T" "$(tagliata '[]')") rollback;"
assert_sql_fails_with 23514 "due cotture sulla stessa tagliata non partono" "
$(inizio) $(invia "$T" "$(tagliata '[{"name":"Al sangue","price_delta_cents":0},{"name":"Ben cotta","price_delta_cents":100}]')") rollback;"
assert_sql_fails_with 23514 "una variante libera non vale come cottura" "
$(inizio) $(invia "$T" "$(tagliata '[{"name":"Senza sale","price_delta_cents":0}]')") rollback;"
assert "2100" "con la cottura parte, e lo scarto si paga" "
$(inizio) $(invia "$T" "$(tagliata "$COTTA")")
select unit_price_cents from order_lines where order_id = $O; rollback;"
assert_sql_fails_with 23514 "la tagliata dentro un menu' vuole la cottura" "
$(inizio) $(invia "$T" "$(menu '{}')") rollback;"
assert "Menu 06:2900:0 Tagliata 06:0:1" "nel menu' la cottura arriva in cucina e il supplemento sta sul menu'" "
$(inizio) $(invia "$T" "$(menu "{\"variants\":$COTTA}")")
select string_agg(item_name || ':' || unit_price_cents || ':' || jsonb_array_length(variants), ' ' order by item_name)
  from order_lines where order_id = $O; rollback;"
assert "2900" "la postazione puo' chiedere il supplemento di un menu'" "
$(inizio) select 2500 + combo_delta(current_setting('em06.menu')::uuid, jsonb_build_array(jsonb_build_object(
  'group_id', current_setting('em06.gruppo'), 'menu_item_id', current_setting('em06.tagliata'), 'variants', '$COTTA'::jsonb))); rollback;"
for caso in \
  '[{"name":"A","price_delta_cents":0}]|[{"name":"G","min_choices":1,"max_choices":1}]|un gruppo senza varianti' \
  '[{"name":"A","price_delta_cents":0,"group":"X"}]|[]|una variante in un gruppo che non esiste' \
  '[{"name":"A","price_delta_cents":0,"group":"G"}]|[{"name":"G","min_choices":1,"max_choices":0}]|un massimo sotto il minimo' \
  '[{"name":"A","price_delta_cents":0,"group":"G"}]|[{"name":"G","min_choices":1}]|un gruppo senza massimo' \
  '[{"name":"A","price_delta_cents":0,"group":"G"},{"name":"A","price_delta_cents":5}]|[{"name":"G","min_choices":1,"max_choices":1}]|due varianti omonime'; do
  IFS='|' read -r varianti gruppi nome <<<"$caso"
  assert_sql_fails_with 23514 "non si salva $nome" "
begin; $(come admin) update menu_items set variants = '$varianti', variant_groups = '$gruppi' where name = 'Bruschetta'; rollback;"
done
assert "1" "l'ordine gia' pagato di un portale entra anche senza la cottura" "
begin; $(scena)
insert into external_menu_map (source, external_ref, menu_item_id) values ('p06', 'x', current_setting('em06.tagliata')::uuid);
$(fai "interno.importa_ordine('p06', 'o1', 'delivery', 1, 'n', '[{\"external_item_ref\":\"x\",\"quantity\":1,\"course\":2}]')")
select count(*) from order_lines l join orders o on o.id = l.order_id where o.external_source = 'p06' and not l.held; rollback;"

echo "-- portate (00046)"
PRIMA="$(riga Bruschetta 1)"; SECONDA="$(riga Margherita 2)"; TERZA="$(riga Tagliere 3)"
assert "Bruschetta:via Margherita:aspetta Tagliere:aspetta" "parte la prima portata, le altre aspettano" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA" "$TERZA") $righe; rollback;"
assert "Margherita:via Tagliere:aspetta" "chi ordina solo dai secondi non aspetta nessuno" "
$(inizio) $(invia "$T" "$SECONDA" "$TERZA") $righe; rollback;"
assert "Margherita" "la chiamata fa partire i secondi e restituisce solo quelli" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA" "$TERZA")
select string_agg(item_name, ' ') from fire_course($O, 2); rollback;"
assert "0" "una seconda chiamata non fa partire niente" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA") $(fai "fire_course($O, 2)")
select count(*) from fire_course($O, 2); rollback;"
assert "Bruschetta:via Caffè:via Margherita:via Tagliere:via" "chiamare il dolce fa partire anche quello che lo precede" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA" "$TERZA" "$(riga Caffè 1)") $(fai "fire_course($O, 3)") $righe; rollback;"
assert "Bruschetta:via Diavola:via Margherita:via" "un altro secondo dopo la chiamata parte subito" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA") $(fai "fire_course($O, 2)") $(invia "$T" "$(riga Diavola 2)") $righe; rollback;"
assert "Bruschetta:via Tagliere:via" "il dolce ordinato a tavola sparecchiata parte da solo" "
$(inizio) $(invia "$T" "$PRIMA") $(servi) $(invia "$T" "$TERZA") $righe; rollback;"
assert "Bruschetta:via Diavola:aspetta Margherita:aspetta" "se i secondi aspettano, un altro secondo si mette in fila" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA") $(servi) $(invia "$T" "$(riga Diavola 2)") $righe; rollback;"
assert "0" "al banco non aspetta niente" "
$(inizio) $(invia "current_setting('em06.b')::uuid" "$PRIMA" "$SECONDA")
select count(*) from order_lines l join orders o on o.id = l.order_id
 where o.table_id = current_setting('em06.b')::uuid and l.held; rollback;"
assert "Bruschetta:via Margherita:via" "rispedire la stessa comanda non trattiene quello che e' partito" "
$(inizio) $(fai "submit_order('00000000-0000-4000-8000-000000000601', $T, 2, null, jsonb_build_array($PRIMA, $SECONDA))")
$(fai "fire_course($O, 2)")
$(fai "submit_order('00000000-0000-4000-8000-000000000601', $T, 2, null, jsonb_build_array($PRIMA, $SECONDA))")
$righe; rollback;"
assert "t" "il passe vede quello che aspetta" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA")
select held and fired_at is null from kitchen_lines where order_id = $O and course = 2; rollback;"
assert_sql_fails_with 23514 "la cucina non lavora una portata non chiamata" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA")
update order_lines set status = 'in_preparazione' where order_id = $O and held; rollback;"
assert_sql_fails_with 42501 "la cucina non chiama le portate" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA") $(come cucina) $(fai "fire_course($O, 2)") rollback;"
assert_sql_fails_with 42501 "senza turno non si chiama" "
begin; $(scena) $(come sala) $(invia "$T" "$PRIMA" "$SECONDA") $(fai "fire_course($O, 2)") rollback;"
assert_sql_fails_with 42501 "una postazione non si fa partire la portata da sola" "
$(inizio) $(invia "$T" "$PRIMA" "$SECONDA") update order_lines set fired_at = now() where order_id = $O; rollback;"

echo "-- annulla al passe (00047)"
assert "inviata|t|t|t" "tornando indietro spariscono i tempi del tocco sbagliato" "
$(inizio) $(invia "$T" "$PRIMA") $(come cucina)
update order_lines set status = 'in_preparazione' where order_id = $O;
update order_lines set status = 'pronta' where order_id = $O;
update order_lines set status = 'servita' where order_id = $O;
update order_lines set status = 'inviata' where order_id = $O;
select status, started_at is null, ready_at is null, served_at is null from order_lines where order_id = $O; rollback;"
assert "pronta|f|f|t" "annullare un «servita» conserva i tempi di prima" "
$(inizio) $(invia "$T" "$PRIMA") $(come cucina)
update order_lines set status = 'in_preparazione' where order_id = $O;
update order_lines set status = 'pronta' where order_id = $O;
update order_lines set status = 'servita' where order_id = $O;
update order_lines set status = 'pronta' where order_id = $O;
select status, started_at is null, ready_at is null, served_at is null from order_lines where order_id = $O; rollback;"

echo "-- disdetta (00048)"
prenota() { fai "set_config('em06.r', save_reservation(null, 'Rossi', null, '2031-01-01 20:00+01', '2031-01-01 22:00+01', 4, $T, null, null)::text, true)"; }
stato() { fai "set_reservation_status(current_setting('em06.r')::uuid, '$1')"; }
assert "attesa,disdetta" "la disdetta libera il tavolo" "
$(inizio cassa) $(prenota) $(stato disdetta) $(prenota)
select string_agg(status, ',' order by status) from reservations where table_id = $T; rollback;"
assert_sql_fails_with 23P01 "una disdetta non torna viva se il tavolo e' stato ridato" "
$(inizio cassa) $(prenota) $(stato disdetta) $(fai "set_config('em06.vecchia', current_setting('em06.r'), true)") $(prenota)
$(fai "set_reservation_status(current_setting('em06.vecchia')::uuid, 'confermata')") rollback;"
assert_sql_fails_with EMCAP "una disdetta che torna viva ripassa dalla capienza" "
begin; $(scena) update reservation_settings set max_covers = 4; $(come cassa) $(prenota) $(stato disdetta)
$(fai "save_reservation(null, 'Bianchi', null, '2031-01-01 20:00+01', '2031-01-01 22:00+01', 2, null, null, null)")
$(stato attesa) rollback;"
assert "0" "una disdetta non conta nella capienza" "
$(inizio cassa) $(prenota) $(stato disdetta)
select reservation_peak_covers('2031-01-01 20:00+01', '2031-01-01 22:00+01', null); rollback;"
assert_sql_fails_with 23514 "chi e' gia' a tavola non disdice" "
$(inizio cassa) $(prenota) $(stato arrivata) $(stato disdetta) rollback;"
assert_sql_fails_with 42501 "la cucina non disdice" "
$(inizio cassa) $(prenota) $(come cucina) $(stato disdetta) rollback;"

echo "SALA E CUCINA DB OK"
