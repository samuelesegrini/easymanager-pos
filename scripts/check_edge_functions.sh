#!/bin/bash
# Prova le Edge Functions davvero: le serve in locale e ci spara contro i payload
# di fixture — gli STESSI file usati dai test Swift dei driver, così le due
# implementazioni del parsing (TypeScript nella funzione, Swift nel package) non
# possono divergere senza che qualcosa diventi rosso.
set -euo pipefail
cd "$(dirname "$0")/.."

CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
SECRET="segreto-di-prova"
PORT=54321
FIXTURES="Incubator/Integrations/EMDeliverect/Tests/EMDeliverectTests/Fixtures"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }

# La mappa dei piatti deve esistere, altrimenti l'import rifiuta (giustamente).
db_query "insert into external_menu_map (source, external_ref, menu_item_id)
          select 'deliverect','SKU-MARGHERITA', id from menu_items where name='Margherita'
          on conflict do nothing;
          -- Le fixture se le mette l'harness: un altro test potrebbe aver
          -- lasciato questi piatti esauriti, e l'import li rifiuterebbe con
          -- un errore che sembra della funzione e invece e' di stato condiviso.
          update menu_items set sold_out = false, sold_out_at = null
            where name in ('Margherita','Caffè');
          insert into external_menu_map (source, external_ref, menu_item_id)
          select 'deliverect','SKU-COCA', id from menu_items where name='Caffè'
          on conflict do nothing;" >/dev/null

SERVE_LOG=$(mktemp)
# Un file vero, non una <(...): la CLI non legge da una pipe, e senza segreti ogni
# evento firmato verrebbe rifiutato.
ENV_FILE=$(mktemp)
printf "DELIVERECT_WEBHOOK_SECRET=%s\nTHEFORK_WEBHOOK_SECRET=%s\nGOOGLE_WEBHOOK_SECRET=%s\n" "$SECRET" "$SECRET" "$SECRET" >"$ENV_FILE"
supabase functions serve --no-verify-jwt --env-file "$ENV_FILE" \
  > "$SERVE_LOG" 2>&1 &
SERVE_PID=$!
cleanup() { kill "$SERVE_PID" 2>/dev/null || true; wait "$SERVE_PID" 2>/dev/null || true; rm -f "$ENV_FILE"; }
trap cleanup EXIT

# Attende che sia pronta LA FUNZIONE, non la porta: sul 54321 c'è il gateway, che
# risponde 404 anche mentre il runtime si sta ancora alzando. Pronta = risponde 401
# (rifiuta il payload non firmato), che è già il comportamento giusto.
ready=0
for _ in $(seq 1 45); do
  code=$(curl -s -o /dev/null -w "%{http_code}" -m 5 \
    "http://127.0.0.1:$PORT/functions/v1/delivery-webhook" \
    -X POST -H "Content-Type: application/json" -d '{}' 2>/dev/null || echo 000)
  if [ "$code" = "401" ]; then ready=1; break; fi
  sleep 2
done
if [ "$ready" != "1" ]; then
  echo "FAIL: le funzioni non rispondono su :$PORT" >&2; tail -20 "$SERVE_LOG" >&2; exit 1
fi

post() {  # $1 = file payload, $2 = firma (vuota = nessuna)
  local body sig args
  body="$(cat "$1")"
  sig="$2"
  args=(-s -o /tmp/em_edge_body -w "%{http_code}" -m 20
        -X POST "http://127.0.0.1:$PORT/functions/v1/delivery-webhook"
        -H "Content-Type: application/json" --data-binary "$body")
  [ -n "$sig" ] && args+=(-H "x-deliverect-signature: $sig")
  curl "${args[@]}"
}
sign() { printf '%s' "$(cat "$1")" | openssl dgst -sha256 -hmac "$SECRET" | awk '{print $2}'; }

fail() { echo "FAIL: $1" >&2; [ -f /tmp/em_edge_body ] && cat /tmp/em_edge_body >&2; exit 1; }

# 1. Un evento NON firmato non deve scrivere niente.
before=$(db_query "select count(*) from webhook_events")
code=$(post "$FIXTURES/order_simple.json" "")
[ "$code" = "401" ] || fail "payload non firmato accettato (HTTP $code)"
after=$(db_query "select count(*) from webhook_events")
[ "$before" = "$after" ] || fail "un evento non firmato ha scritto sul database"

# 2. Firma sbagliata: idem.
code=$(post "$FIXTURES/order_simple.json" "00deadbeef")
[ "$code" = "401" ] || fail "firma errata accettata (HTTP $code)"

# 3. Evento firmato: entra come ordine delivery.
db_query "delete from orders where external_source='deliverect' and external_ref='GLOVO-8871';
          delete from webhook_events where source='deliverect' and external_id='GLOVO-8871';" >/dev/null
code=$(post "$FIXTURES/order_simple.json" "$(sign "$FIXTURES/order_simple.json")")
[ "$code" = "200" ] || fail "evento firmato rifiutato (HTTP $code)"
n=$(db_query "select count(*) from orders where external_source='deliverect' and external_ref='GLOVO-8871' and channel='delivery' and table_id is null")
[ "$n" = "1" ] || fail "ordine delivery non importato"
n=$(db_query "select count(*) from order_lines l join orders o on o.id=l.order_id
              where o.external_ref='GLOVO-8871' and l.unit_price_cents > 0")
[ "$n" = "2" ] || fail "righe importate errate (attese 2 con prezzo congelato, trovate $n)"
# La richiesta tradotta resta sull'evento, per riprovarlo dall'app (00037).
n=$(db_query "select jsonb_array_length(import_request->'p_lines') from webhook_events
              where source='deliverect' and external_id='GLOVO-8871'")
[ "$n" = "2" ] || fail "richiesta d'import non registrata sull'evento ($n)"

# 4. Lo stesso evento due volte non duplica (i portali riprovano).
code=$(post "$FIXTURES/order_simple.json" "$(sign "$FIXTURES/order_simple.json")")
[ "$code" = "200" ] || fail "retry rifiutato (HTTP $code)"
n=$(db_query "select count(*) from orders where external_ref='GLOVO-8871'")
[ "$n" = "1" ] || fail "il retry ha duplicato l'ordine ($n)"

# 5. Un payload malformato viene rifiutato con 4xx e l'errore resta nel diario.
code=$(post "$FIXTURES/order_malformed.json" "$(sign "$FIXTURES/order_malformed.json")")
[ "$code" = "400" ] || fail "payload malformato accettato (HTTP $code)"

# ---- prenotazioni: stessi principi, due portali con forme diverse ----
TF="Incubator/Integrations/EMTheFork/Tests/EMTheForkTests/Fixtures/reservation.json"
GR="Incubator/Integrations/EMGoogleReserve/Tests/EMGoogleReserveTests/Fixtures/booking.json"

post_booking() {  # $1 = portale, $2 = file, $3 = firma
  local args=(-s -o /tmp/em_edge_body -w "%{http_code}" -m 20
              -X POST "http://127.0.0.1:$PORT/functions/v1/booking-webhook/$1"
              -H "Content-Type: application/json" --data-binary "$(cat "$2")")
  [ -n "$3" ] && args+=(-H "x-webhook-signature: $3")
  curl "${args[@]}"
}

# 6. Anche qui: senza firma non entra niente.
code=$(post_booking thefork "$TF" "")
[ "$code" = "401" ] || fail "prenotazione non firmata accettata (HTTP $code)"

# 7. Un portale sconosciuto non si indovina.
code=$(post_booking portale-inventato "$TF" "$(sign "$TF")")
[ "$code" = "404" ] || fail "portale sconosciuto accettato (HTTP $code)"

# 8. TheFork firmato: entra in agenda, SENZA tavolo.
db_query "delete from reservations where external_source in ('thefork','google');
          delete from webhook_events where source in ('thefork','google');" >/dev/null
code=$(post_booking thefork "$TF" "$(sign "$TF")")
[ "$code" = "200" ] || fail "prenotazione TheFork rifiutata (HTTP $code)"
n=$(db_query "select count(*) from reservations
              where external_source='thefork' and external_ref='TF-556677'
                and table_id is null and covers=4")
[ "$n" = "1" ] || fail "prenotazione TheFork non importata correttamente"

# 9. Retry: nessun doppione.
code=$(post_booking thefork "$TF" "$(sign "$TF")")
n=$(db_query "select count(*) from reservations where external_ref='TF-556677'")
[ "$n" = "1" ] || fail "il retry ha duplicato la prenotazione ($n)"

# 10. Google, che manda epoch in stringa: stessa strada, stesso risultato.
code=$(post_booking google "$GR" "$(sign "$GR")")
[ "$code" = "200" ] || fail "prenotazione Google rifiutata (HTTP $code)"
n=$(db_query "select count(*) from reservations
              where external_source='google' and external_ref='GR-889900' and table_id is null")
[ "$n" = "1" ] || fail "prenotazione Google non importata"

# Pulizia: l'harness non lascia scorie.
db_query "delete from orders where external_source='deliverect' and external_ref='GLOVO-8871';
          delete from reservations where external_source in ('thefork','google');
          delete from webhook_events where source in ('deliverect','thefork','google');" >/dev/null

echo "EDGE FUNCTIONS OK"
