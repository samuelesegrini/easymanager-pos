#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Package tests =="
for pkg in Packages/*/; do
  echo "-- $pkg"
  (cd "$pkg" && swift test)
done

echo "== App build =="
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3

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
  echo "== Edge Functions =="
  ./scripts/check_edge_functions.sh
  echo "== Integration tests =="
  (cd Packages/EMCore && EM_IT=1 swift test)
  (cd Packages/EMKitchenDisplay && EM_IT=1 swift test)
  (cd Packages/EMCheckout && EM_IT=1 swift test)
  (cd Packages/EMInventoryManager && EM_IT=1 swift test)
fi
echo "VERIFY OK"
