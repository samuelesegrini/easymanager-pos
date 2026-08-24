#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Package architecture =="
./scripts/check_package_architecture.sh

echo "== Root package tests =="
swift test --enable-all-traits

echo "== Root package release build =="
swift build -c release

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
  echo "== Private app/backend integration tests =="
  (cd Packages/EMCore && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMKitchenDisplay && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMCheckout && EM_IT=1 swift test --enable-all-traits)
  (cd Packages/EMInventoryManager && EM_IT=1 swift test --enable-all-traits)
fi
echo "VERIFY OK"
