#!/bin/bash
# Scambia il codice di attivazione di Satispay con una coppia di chiavi, e mette
# i segreti nel progetto Supabase collegato (`supabase link`).
#
#   ./scripts/attiva_satispay.sh            produzione
#   ./scripts/attiva_satispay.sh --prova    ambiente di prova di Satispay
#
# Il codice vale una volta sola: se qualcosa va storto dopo la registrazione la
# chiave resta nella cartella che lo script indica.
set -euo pipefail

SERVIZIO=https://authservices.satispay.com
[ "${1:-}" != --prova ] || SERVIZIO=https://staging.authservices.satispay.com

read -rp "Codice di attivazione: " CODICE
[ -n "$CODICE" ] || { echo "ERRORE: serve il codice" >&2; exit 1; }

TMP="$(mktemp -d)"
chmod 700 "$TMP"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out "$TMP/privata.pem" 2>/dev/null
openssl pkey -in "$TMP/privata.pem" -pubout -out "$TMP/pubblica.pem"

RISPOSTA="$(jq -n --arg token "$CODICE" --rawfile chiave "$TMP/pubblica.pem" \
              '{public_key: $chiave, token: $token}' \
  | curl -sS -X POST "$SERVIZIO/g_business/v1/authentication_keys" \
      -H "Content-Type: application/json" --data-binary @-)"
KEY_ID="$(jq -r '.key_id // empty' <<<"$RISPOSTA")"
if [ -z "$KEY_ID" ]; then
  rm -rf "$TMP"
  echo "ERRORE: Satispay ha risposto: $RISPOSTA" >&2; exit 1
fi

{
  echo "SATISPAY_URL=$SERVIZIO"
  echo "SATISPAY_KEY_ID=$KEY_ID"
  printf 'SATISPAY_PRIVATE_KEY="%s"\n' "$(awk '{printf "%s\\n", $0}' "$TMP/privata.pem")"
} > "$TMP/segreti"
if ! supabase secrets set --env-file "$TMP/segreti"; then
  echo "ERRORE: i segreti non sono stati salvati. Sono in $TMP/segreti: riprova con" >&2
  echo "  supabase secrets set --env-file $TMP/segreti    e poi cancella la cartella" >&2
  exit 1
fi
rm -rf "$TMP"
echo "OK: Satispay attivato"
