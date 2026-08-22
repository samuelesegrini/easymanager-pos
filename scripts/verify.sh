#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# I trait SwiftPM sono disabilitati per default, e il codice dietro `#if Trait`
# semplicemente non viene compilato: senza `--enable-all-traits` le suite che lo
# verificano non falliscono, spariscono. E' successo con EMCheckout, dove
# `CheckoutSupportTraitTests` non e' mai stato eseguito da nessuno.
echo "== Package tests =="
for pkg in Packages/*/; do
  echo "-- $pkg"
  (cd "$pkg" && swift test --enable-all-traits)
done

echo "== App build =="
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3

# I test dell'app girano su un simulatore vero, non sulla destinazione generica:
# servono a eseguirli, non solo a compilarli. Da Piano 9 a Piano 10 questo passo
# mancava e `EasyManagerTests` ha smesso di compilare senza che nulla protestasse.
# Lo scheme fissa lingua e regione italiane: le frasi di Siri sono asserite in
# italiano, plurali compresi.
echo "== App tests =="
xcodebuild test -project EasyManager.xcodeproj -scheme EasyManager \
  -destination "${EM_TEST_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro}" | tail -3

# Fuori dal blocco EM_IT: e' grep, non gli serve il database. Gira sempre, cosi'
# una regressione sul design system si vede anche in una verifica veloce.
echo "== UI check =="
./scripts/check_ui.sh

if [ "${EM_IT:-0}" = "1" ]; then
  echo "== DB check =="
  ./scripts/check_db.sh
  echo "== Order DB harnesses =="
  ./scripts/check_orders_db.sh
  ./scripts/check_open_order_concurrency.sh
  ./scripts/check_order_line_lock.sh
  ./scripts/check_order_harness_cleanup.sh
  echo "== Kitchen DB harness =="
  ./scripts/check_kitchen_db.sh
  echo "== Payments DB harness =="
  ./scripts/check_payments_db.sh
  echo "== Inventory DB harness =="
  ./scripts/check_inventory_db.sh
  ./scripts/check_magazzino_costo_db.sh
  ./scripts/check_personale_db.sh
  echo "== Reservations DB harness =="
  ./scripts/check_reservations_db.sh
  echo "== Loyalty DB harness =="
  ./scripts/check_loyalty_db.sh
  echo "== Integrations DB harness =="
  ./scripts/check_integrations_db.sh
  echo "== Menu editor DB harness =="
  ./scripts/check_menu_editor_db.sh
  echo "== Listini DB harness =="
  ./scripts/check_listini_db.sh
  echo "== Banco DB harness =="
  ./scripts/check_banco_db.sh
  echo "== Sospesi DB harness =="
  ./scripts/check_sospesi_db.sh
  echo "== Fiscal DB harness =="
  ./scripts/check_fiscal_db.sh
  echo "== Mancia e sconto DB harness =="
  ./scripts/check_mancia_sconto_db.sh
  echo "== Combo DB harness =="
  ./scripts/check_combo_db.sh
  echo "== Feedback DB harness =="
  ./scripts/check_feedback_db.sh
  echo "== Edge Functions =="
  ./scripts/check_edge_functions.sh
  ./scripts/check_postazioni_edge.sh
  echo "== Integration tests =="
  (cd Packages/EMCore && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMKitchenDisplay && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMCheckout && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMInventoryManager && EM_IT=1 swift test --enable-all-traits)
fi
echo "VERIFY OK"
