#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

SYMBOLS="DerivedData/docc-symbol-graphs"
ARCHIVES="DerivedData/docc-archives"
WORK="DerivedData/docc-work"

modules=(
  EMEssentials
  EMMoney
  EMHardwareKit
  EMHardwareKitTesting
  EMFiscalIT
  EMFiscalITTesting
  EMEpsonEPOS
  EMRCHPrintF
  EMCustomRT
  EMXonXoff
  EMESCPOS
  EMECR17
  EMDesignSystem
  EMFloorPlan
  EMFloorPlanUI
  EMFloorPlanTesting
  EMOrderTaking
  EMOrderTakingUI
  EMOrderTakingHardware
  EMOrderTakingTesting
  EMKitchenDisplay
  EMKitchenDisplayUI
  EMKitchenDisplayTesting
  EMInventory
  EMInventoryUI
  EMInventoryTesting
  EMLoyalty
  EMLoyaltyUI
  EMLoyaltyTesting
  EMReservations
  EMReservationsUI
  EMReservationsTesting
  EMCheckout
  EMCheckoutUI
  EMCheckoutFiscalIT
  EMCheckoutTesting
)

catalog_for() {
  case "$1" in
    EMMoney) echo "Packages/EMMoney/Sources/EMMoney/EMMoney.docc" ;;
    EMHardwareKit) echo "Packages/EMHardwareKit/Sources/EMHardwareKit/EMHardwareKit.docc" ;;
    EMFiscalIT) echo "Packages/EMFiscalIT/Sources/EMFiscalIT/EMFiscalIT.docc" ;;
    EMEpsonEPOS) echo "Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EMEpsonEPOS.docc" ;;
    EMRCHPrintF) echo "Packages/EMRCHPrintF/Sources/EMRCHPrintF/EMRCHPrintF.docc" ;;
    EMCustomRT) echo "Packages/EMCustomRT/Sources/EMCustomRT/EMCustomRT.docc" ;;
    EMXonXoff) echo "Packages/EMXonXoff/Sources/EMXonXoff/EMXonXoff.docc" ;;
    EMESCPOS) echo "Packages/EMESCPOS/Sources/EMESCPOS/EMESCPOS.docc" ;;
    EMECR17) echo "Packages/EMECR17/Sources/EMECR17/EMECR17.docc" ;;
    EMDesignSystem) echo "Packages/EMDesignSystem/Sources/EMDesignSystem/EMDesignSystem.docc" ;;
    EMFloorPlan) echo "Packages/EMFloorPlan/Sources/EMFloorPlan/EMFloorPlan.docc" ;;
    EMOrderTaking) echo "Packages/EMOrderTaking/Sources/EMOrderTaking/EMOrderTaking.docc" ;;
    EMCheckout) echo "Packages/EMCheckout/Sources/EMCheckout/EMCheckout.docc" ;;
    EMCheckoutUI) echo "Packages/EMCheckout/Sources/EMCheckoutUI/EMCheckoutUI.docc" ;;
    *) echo "" ;;
  esac
}

mkdir -p "$SYMBOLS" "$ARCHIVES" "$WORK"
find "$ARCHIVES" -mindepth 1 -depth -delete
if [[ "${DOCS_CLEAN:-0}" == "1" ]]; then
  find "$SYMBOLS" "$WORK" -mindepth 1 -depth -delete
fi

echo "== Extract symbol graphs =="
swift build \
  --scratch-path "$WORK/build" \
  -Xswiftc -emit-symbol-graph \
  -Xswiftc -emit-symbol-graph-dir \
  -Xswiftc "$PWD/$SYMBOLS"

for module in "${modules[@]}"; do
  echo "== DocC: $module =="
  module_symbols="$WORK/$module"
  if [[ -d "$module_symbols" ]]; then
    find "$module_symbols" -mindepth 1 -depth -delete
  fi
  mkdir -p "$module_symbols"

  while IFS= read -r graph; do
    cp "$graph" "$module_symbols/"
  done < <(
    find "$SYMBOLS" -type f \
      \( -name "$module.symbols.json" -o -name "$module@*.symbols.json" \) \
      -print
  )

  if ! find "$module_symbols" -type f -name '*.symbols.json' -print -quit | grep -q .; then
    echo "ERROR: no symbol graph generated for $module" >&2
    exit 1
  fi

  catalog="$(catalog_for "$module")"
  args=(
    convert
    --additional-symbol-graph-dir "$module_symbols"
    --fallback-display-name "$module"
    --fallback-bundle-identifier "com.easymanager.$module"
    --fallback-default-module-kind "Library"
    --output-path "$ARCHIVES/$module.doccarchive"
    --warnings-as-errors
    --checkout-path "$PWD"
    --source-service github
    --source-service-base-url "https://github.com/samuelesegrini/easymanager-pos/blob/main"
    --enable-experimental-external-link-support
  )
  while IFS= read -r dependency_archive; do
    args+=(--dependency "$dependency_archive")
  done < <(find "$ARCHIVES" -mindepth 1 -maxdepth 1 -type d -name '*.doccarchive' -print | sort)
  if [[ -n "$catalog" ]]; then
    args+=("$catalog")
  fi
  xcrun docc "${args[@]}"
done

echo "DOCC OK: ${#modules[@]} public modules -> $ARCHIVES"

if [[ "${1:-}" == "--open" ]]; then
  open "$ARCHIVES"
fi
