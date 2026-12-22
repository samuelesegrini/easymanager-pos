#!/bin/bash
# Controlla un progetto prima di metterci sopra il locale. Legge soltanto.
#
#   EM_DATABASE_URL=… EM_SUPABASE_URL=https://….supabase.co EM_SUPABASE_ANON_KEY=… \
#     ./scripts/check_produzione.sh
#
# La chiave e' quella pubblica, la stessa che va dentro l'app.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${EM_SUPABASE_URL:?serve EM_SUPABASE_URL, indirizzo del progetto}"
: "${EM_SUPABASE_ANON_KEY:?serve EM_SUPABASE_ANON_KEY, la chiave pubblica del progetto}"
source scripts/pg.sh

MALE=0
esito() {  # esito <atteso> <ottenuto> <cosa>
  if [ "$1" = "$2" ]; then echo "ok   $3"
  else echo "NO   $3 (atteso «$1», trovato «$2»)"; MALE=1; fi
}
http() { curl -s -m 20 -w '\n%{http_code}' "$@" || true; }

ULTIMA="$(ls supabase/migrations | tail -1 | cut -d_ -f1)"
esito "$ULTIMA" "$(ultima_migrazione)" "il database e' aggiornato all'ultima migrazione"
esito 0 "$(pg_query "select count(*) from auth.users where email like '%@dev.local'")" \
  "nessuna postazione di prova"
esito 0 "$(pg_query "select count(*) from public.staff s,
    (values ('Titolare','9999'), ('Mario','1111'), ('Anna','2222')) p(nome, pin)
  where s.name = p.nome and s.pin_hash = extensions.crypt(p.pin, s.pin_hash)")" \
  "nessun PIN di prova"
esito 0 "$(pg_query "select count(*) from auth.users u
  where not exists (select 1 from public.stations s where s.auth_user_id = u.id)")" \
  "nessun accesso senza postazione"
esito t "$(pg_query "select exists (select 1 from public.stations where role = 'admin')
  and exists (select 1 from public.staff where active and 'titolare' = any (permissions))")" \
  "ci sono una postazione admin e un titolare"
esito 0 "$(pg_query "select count(*) from pg_class
  where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity")" \
  "ogni tabella ha le sue regole di accesso"
esito 1 "$(pg_query "select count(*) from cron.job where jobname = 'pulisci-dati-personali' and active")" \
  "la pulizia notturna dei dati personali e' in programma"

# Con le iscrizioni aperte chiunque abbia l'app si crea un utente: non leggerebbe
# niente, ma entrerebbe.
ISCRIZIONI="$(curl -s -m 20 "$EM_SUPABASE_URL/auth/v1/settings" -H "apikey: $EM_SUPABASE_ANON_KEY" \
  | grep -o '"disable_signup": *[a-z]*' | tr -d ' ' | cut -d: -f2 || true)"
esito true "$ISCRIZIONI" "le iscrizioni sono chiuse"

# Un 401 non basta: se il JWT fosse richiesto, a rispondere sarebbe la
# piattaforma, e i portali resterebbero fuori anche con la firma giusta.
for percorso in delivery-webhook booking-webhook/thefork; do
  RISPOSTA="$(http -X POST "$EM_SUPABASE_URL/functions/v1/$percorso" -d '{}')"
  esito '{"error":"firma non valida"} 401' "$(echo $RISPOSTA)" \
    "$percorso risponde e rifiuta chi non firma"
done
esito 401 "$(http -X POST "$EM_SUPABASE_URL/functions/v1/crea-postazione" -d '{}' | tail -1)" \
  "crea-postazione rifiuta chi non e' entrato"

[ "$MALE" = "0" ] || { echo "PRODUZIONE NON PRONTA" >&2; exit 1; }
echo "PRODUZIONE OK"
