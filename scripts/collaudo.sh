#!/bin/bash
# Un servizio intero senza apparecchi veri: l'app, il Supabase locale e il locale
# finto di `locale_finto.py`. Serve un Mac con Xcode, Docker e `supabase start`.
#
#   scripts/collaudo.sh prove   le prove da capo a fondo (`CollaudoTests`)
#   scripts/collaudo.sh apri    l'app sul simulatore, da usare a mano
#
# AZZERANO IL DATABASE LOCALE: partono da un locale appena aperto. Il simulatore si
# sceglie con EM_SIMULATORE, per nome («iPad Pro 13-inch (M5)») o identificativo.
set -euo pipefail
cd "$(dirname "$0")/.."

FARE="${1:-}"
case "$FARE" in
  prove|apri) ;;
  *) echo "Uso: $0 prove|apri" >&2; exit 2 ;;
esac
if [ "${EM_AZZERA_LOCALE:-0}" != "1" ]; then
  echo "Il collaudo azzera il database Supabase locale. Per lanciarlo: EM_AZZERA_LOCALE=1 $0 $FARE" >&2
  exit 1
fi
source scripts/db_assert.sh

SIMULATORE="${EM_SIMULATORE:-}"
if [ -z "$SIMULATORE" ]; then
  SIMULATORE="$(xcrun simctl list devices available | sed -nE 's/^ *(.*iPad.*) \(([0-9A-F-]{36})\).*/\2/p' | head -1)"
fi
[ -n "$SIMULATORE" ] || { echo "ERROR: nessun simulatore iPad." >&2; exit 1; }
CAMPO=name
[[ "$SIMULATORE" =~ ^[0-9A-Fa-f-]{36}$ ]] && CAMPO=id

echo "-- database da capo"
supabase db reset > /dev/null 2>&1 || { echo "ERROR: supabase db reset non riuscito." >&2; exit 1; }

echo "-- locale finto: http://127.0.0.1:8059"
python3 scripts/locale_finto.py &
FINTO=$!
trap 'kill "$FINTO" 2>/dev/null || true' EXIT
for _ in 1 2 3 4 5 6 7 8 9 10; do
  curl -fsS http://127.0.0.1:8059/stato > /dev/null 2>&1 && break
  sleep 0.5
done
kill -0 "$FINTO" 2>/dev/null || { echo "ERROR: il locale finto non parte (porte 8050-8059 occupate?)." >&2; exit 1; }

xcodegen generate --quiet

if [ "$FARE" = prove ]; then
  TEST_RUNNER_EM_COLLAUDO=1 xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager \
    -destination "platform=iOS Simulator,$CAMPO=$SIMULATORE" \
    -only-testing:EasyManagerTests/CollaudoTests CODE_SIGNING_ALLOWED=NO \
    | grep -E "error:|✘|✔|Test run with|\*\* TEST"
  exit
fi

echo "-- apparecchi del locale puntati su quelli finti"
db_query "
update devices set host = '127.0.0.1:8050', opens_drawer = true where kind = 'fiscal_register';
update devices set host = '127.0.0.1:' || case department when 'cucina' then 8051 when 'pizzeria' then 8052 else 8053 end
 where kind = 'receipt_printer';
insert into devices (name, kind, driver, host, terminal_id, cash_register_id)
  values ('POS', 'payment_terminal', 'ecr17', '127.0.0.1:8054', '12345678', '1');
insert into devices (name, kind, driver, host, prints_bill)
  values ('Preconti', 'receipt_printer', 'escpos', '127.0.0.1:8055', true);"

echo "-- app"
xcrun simctl boot "$SIMULATORE" 2>/dev/null || true
xcrun simctl bootstatus "$SIMULATORE" > /dev/null
PRODOTTI="$(mktemp -d)"
trap 'kill "$FINTO" 2>/dev/null || true; rm -rf "$PRODOTTI"' EXIT
xcodebuild build -project EasyManager.xcodeproj -scheme EasyManager -sdk iphonesimulator \
  -destination "generic/platform=iOS Simulator" CONFIGURATION_BUILD_DIR="$PRODOTTI" CODE_SIGNING_ALLOWED=NO \
  | grep -E "error:|\*\* BUILD" || true
xcrun simctl install "$SIMULATORE" "$PRODOTTI/EasyManager.app"
# L'app passa dal Wi-Fi finto, che dalla pagina si può staccare.
SIMCTL_CHILD_EM_SUPABASE_URL=http://127.0.0.1:8056 \
  xcrun simctl launch --terminate-running-process "$SIMULATORE" com.easymanager.app
open -a Simulator 2>/dev/null || true
open http://127.0.0.1:8059 2>/dev/null || true

cat <<'FINE'

Postazioni (password dev-password): sala1@dev.local, cassa@dev.local,
cucina@dev.local, admin@dev.local.
PIN: Mario 1111 (cameriere), Anna 2222 (cassa), Titolare 9999.
Per chiudere il locale finto: Ctrl-C.
FINE
wait "$FINTO"
