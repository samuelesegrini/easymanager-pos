#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Repository secret history =="
if ! command -v gitleaks >/dev/null 2>&1; then
  echo "gitleaks is required for release verification (brew install gitleaks)" >&2
  exit 1
fi
gitleaks git --redact --no-banner

echo "== Package architecture =="
./scripts/check_package_architecture.sh

echo "== Root manifest =="
swift package dump-package >/dev/null

echo "== Root package tests =="
swift test --enable-all-traits

echo "== Root package release build =="
swift build -c release

echo "== Public consumer fixtures =="
swift build -c release --package-path Fixtures/Consumers

echo "== Public DocC archives =="
./scripts/docs.sh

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
  echo "== Report DB harness =="
  ./scripts/check_report_db.sh
  echo "== Permessi DB harness =="
  ./scripts/check_permessi_db.sh
  echo "== Rifiniture DB harness =="
  ./scripts/check_rifiniture_db.sh
  echo "== Storno e spostamento DB =="
  ./scripts/check_storno_db.sh
  echo "== Cassa 0.5 DB harness =="
  ./scripts/check_cassa_db.sh
  echo "== Sala e cucina 0.6 DB harness =="
  ./scripts/check_sala_cucina_db.sh
  echo "== Feedback DB harness =="
  ./scripts/check_feedback_db.sh
  echo "== Edge Functions =="
  ./scripts/check_edge_functions.sh
  ./scripts/check_postazioni_edge.sh
fi

echo "== Diff hygiene =="
git diff --check

echo "VERIFY OK"
