#!/bin/bash
# Prova la Edge Function `pagamenti` e la migrazione 00051: SumUp, Stripe e
# Satispay sono finti (`finti_servizi_pagamento.py`), tutto il resto è vero.
#
# EM_FUNZIONI_URL salta `supabase functions serve` e usa una funzione già in
# piedi, con i segreti che stampa EM_SOLO_SEGRETI=1.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/db_assert.sh

PORTA_FINTA="${EM_PORTA_FINTA:-18090}"
SERVIZI="http://${EM_HOST_FINTO:-host.docker.internal}:$PORTA_FINTA"
FUNZIONE="${EM_FUNZIONI_URL:-http://127.0.0.1:54321/functions/v1/pagamenti}"
ANON="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
TMP="${EM_CARTELLA:-$(mktemp -d)}"
[ -f "$TMP/chiave.pem" ] || openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$TMP/chiave.pem" 2>/dev/null
openssl pkey -in "$TMP/chiave.pem" -pubout -out "$TMP/pubblica.pem"
cat > "$TMP/segreti" <<EOF
SUMUP_URL=$SERVIZI
SUMUP_API_KEY=sumup-prova
SUMUP_MERCHANT_CODE=MPROVA
STRIPE_URL=$SERVIZI
STRIPE_SECRET_KEY=sk_test_prova
SATISPAY_URL=$SERVIZI
SATISPAY_KEY_ID=chiave-prova
SATISPAY_PRIVATE_KEY=$(awk '{printf "%s\\n", $0}' "$TMP/chiave.pem")
EOF
[ -z "${EM_SOLO_SEGRETI:-}" ] || { echo "$TMP/segreti"; exit 0; }

DISP_SUMUP=05100000-0000-4000-8000-000000000001
DISP_STRIPE=05100000-0000-4000-8000-000000000002
DISP_SATISPAY=05100000-0000-4000-8000-000000000003
ORDINE=05100000-0000-4000-8000-0000000000aa
pulisci_db() {
  db_query "delete from cloud_payments where device_id::text like '05100000-%';
            delete from pos_attempts where order_id = '$ORDINE';
            delete from orders where id = '$ORDINE'; delete from devices where id::text like '05100000-%';" >/dev/null
}
PID=()
chiudi() { [ ${#PID[@]} -eq 0 ] || kill "${PID[@]}" 2>/dev/null || true; pulisci_db || true; }
trap chiudi EXIT
pulisci_db

python3 scripts/finti_servizi_pagamento.py "$PORTA_FINTA" "$TMP/pubblica.pem" >"$TMP/finti.log" 2>&1 & PID+=($!)
if [ -z "${EM_FUNZIONI_URL:-}" ]; then
  supabase functions serve --no-verify-jwt --env-file "$TMP/segreti" >"$TMP/serve.log" 2>&1 & PID+=($!)
fi

fail() { echo "FAIL: $1" >&2; for f in "$TMP"/*.log; do tail -n 20 "$f" >&2; done; exit 1; }
codice=000
for _ in $(seq 1 60); do
  codice=$(curl -s -o /dev/null -w "%{http_code}" -m 5 "$FUNZIONE" -X POST -d '{}' || true)
  [ "$codice" = 401 ] && break; sleep 1
done
[ "$codice" = 401 ] || fail "la funzione non risponde (HTTP $codice)"

token_di() {
  curl -s -X POST "http://127.0.0.1:54321/auth/v1/token?grant_type=password" -H "apikey: $ANON" \
    -H "Content-Type: application/json" -d "{\"email\":\"$1\",\"password\":\"dev-password\"}" | jq -r .access_token
}
ADMIN=$(token_di admin@dev.local); CASSA=$(token_di cassa@dev.local); CUCINA=$(token_di cucina@dev.local)

chiama() {  # token, corpo -> «codice corpo»
  curl -s -w '\n%{http_code}' -m 30 -X POST "$FUNZIONE" -H "Authorization: Bearer $1" \
    -H "Content-Type: application/json" -d "$2" | jq -rs '"\(.[-1]) \(.[0] | tojson)"'
}
atteso() {  # etichetta, valore, filtro jq, risposta
  local ottenuto; ottenuto=$(jq -r "$3" <<<"${4#* }")
  [ "$ottenuto" = "$2" ] || fail "$1 -- atteso '$2', ottenuto '$ottenuto' in: $4"
}
codice() { [ "${3%% *}" = "$2" ] || fail "$1 -- atteso HTTP $2, ottenuto: $3"; }
azione() { chiama "$CASSA" "{\"azione\":\"$1\",\"dispositivo\":\"$2\"}"; }

db_query "insert into devices (id, name, kind, driver, host) values
    ('$DISP_SUMUP', 'Solo', 'payment_terminal', 'sumup', 'rdr_1'),
    ('$DISP_STRIPE', 'S700', 'payment_terminal', 'stripe', 'tmr_1'),
    ('$DISP_SATISPAY', 'Satispay', 'payment_terminal', 'satispay', 'satispay');
  insert into orders (id, channel, covers, status)
    values ('$ORDINE', 'asporto', 1, 'aperto');" >/dev/null

# Un tentativo aperto come lo lascia `begin_pos_attempt`, con quell'importo.
tentativo() {
  db_query "update pos_attempts set status = 'non_pagato', closed_at = now() where order_id = '$ORDINE' and closed_at is null;
    insert into pos_attempts (id, order_id, amount_cents, terminal)
      values (gen_random_uuid(), '$ORDINE', $2, 'online:$1');" >/dev/null
}

echo "-- chi può chiamare"
codice "senza token" 401 "$(chiama "" '{}')"
codice "la cassa non elenca i lettori" 403 "$(chiama "$CASSA" '{"azione":"lettori","fornitore":"sumup"}')"
codice "un fornitore inventato" 400 "$(chiama "$ADMIN" '{"azione":"lettori","fornitore":"constructor"}')"
tentativo $DISP_SUMUP 1000
codice "la cucina non incassa" 403 "$(chiama "$CUCINA" "{\"azione\":\"avvia\",\"dispositivo\":\"$DISP_SUMUP\"}")"
atteso "senza un pagamento aperto non parte niente" non_inviato .stato "$(azione avvia $DISP_STRIPE)"
assert_sql_fails_with 42501 "le righe non si scrivono dall'app" "
  begin; set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
  set local role authenticated; select * from cloud_payments; rollback;"

echo "-- configurazione"
atteso "i lettori SumUp" "Solo cassa" '.lettori[0].nome' "$(chiama "$ADMIN" '{"azione":"lettori","fornitore":"sumup"}')"
atteso "i lettori Stripe" "tmr_1" '.lettori[0].id' "$(chiama "$ADMIN" '{"azione":"lettori","fornitore":"stripe"}')"
atteso "un Solo nuovo" "rdr_nuovo" '.lettori[0].id' "$(chiama "$ADMIN" '{"azione":"abbina","fornitore":"sumup","codice":"ABCD1234","nome":"Bar"}')"
for d in $DISP_SUMUP $DISP_STRIPE $DISP_SATISPAY; do
  atteso "il dispositivo risponde" true .pronto "$(azione prova $d)"
done

for d in $DISP_SUMUP $DISP_STRIPE $DISP_SATISPAY; do
  nome=$(db_query "select driver from devices where id = '$d'")
  echo "-- $nome"

  tentativo $d 1000
  avvio=$(azione avvia $d)
  atteso "$nome parte" in_corso .stato "$avvio"
  [ "$nome" != satispay ] || atteso "satispay dà il QR" true '.qr | startswith("S6Y-PAY--")' "$avvio"
  atteso "$nome: lo stesso importo non parte due volte" incerto .stato "$(azione avvia $d)"
  atteso "$nome aspetta il cliente" in_corso .stato "$(azione stato $d)"
  # Stripe si legge in due posti: il lettore finisce un giro prima del pagamento.
  [ "$nome" != stripe ] || azione stato $d >/dev/null
  atteso "$nome approva" approvato .stato "$(azione stato $d)"
  finito=$(azione stato $d)
  atteso "$nome ricorda l'esito" approvato .stato "$finito"
  atteso "$nome dà il riferimento" true '(.riferimento | length) > 0 and .importo == 1000 and .iniziato != null' "$finito"

  tentativo $d 1002; atteso "$nome: un no prima di partire si può ritentare" non_inviato .stato "$(azione avvia $d)"

  tentativo $d 1004; azione avvia $d >/dev/null
  annullo=$(azione annulla $d)
  if [ "$nome" = sumup ]; then
    # SumUp non lo dice subito: si aspetta che il lettore torni fermo.
    atteso "sumup non lo dà subito per annullato" in_corso .stato "$annullo"
    sleep 6; annullo=$(azione stato $d)
  fi
  atteso "$nome si annulla" annullato .stato "$annullo"

  tentativo $d 1005; azione avvia $d >/dev/null
  atteso "$nome: pagato mentre si annullava resta pagato" approvato .stato "$(azione annulla $d)"
done

echo "-- i casi storti"
tentativo $DISP_SUMUP 1001; azione avvia $DISP_SUMUP >/dev/null; azione stato $DISP_SUMUP >/dev/null
atteso "sumup: rifiutato" negato .stato "$(azione stato $DISP_SUMUP)"
tentativo $DISP_SUMUP 1003
atteso "sumup: un errore 500 non è un rifiuto" incerto .stato "$(azione avvia $DISP_SUMUP)"
atteso "sumup: e resta un dubbio" incerto .stato "$(azione stato $DISP_SUMUP)"
tentativo $DISP_STRIPE 1001; azione avvia $DISP_STRIPE >/dev/null; azione stato $DISP_STRIPE >/dev/null
rifiuto=$(azione stato $DISP_STRIPE)
atteso "stripe: rifiutato" negato .stato "$rifiuto"
atteso "stripe: dice perché" "Fondi insufficienti" .dettaglio "$rifiuto"
tentativo $DISP_STRIPE 1003
atteso "stripe: risposta persa, il dubbio resta" incerto .stato "$(azione avvia $DISP_STRIPE)"
atteso "stripe: e la verifica trova l'incasso" approvato .stato "$(azione stato $DISP_STRIPE)"
tentativo $DISP_SATISPAY 1003
atteso "satispay: un codice mai mostrato non lo paga nessuno" non_inviato .stato "$(azione avvia $DISP_SATISPAY)"

echo "OK: pagamenti online"
