#!/usr/bin/env bash
#
# Genera la documentazione DocC di tutti i pacchetti del progetto.
#
# Per ogni pacchetto produce un archivio .doccarchive (apribile con Xcode o con
# un doc viewer DocC) sotto DerivedData/, che è già in .gitignore.
#
# Uso:
#   scripts/docs.sh          genera gli archivi
#   scripts/docs.sh --open   genera e apre il primo archivio in Xcode
#
# In Xcode si può anche usare Product ▸ Build Documentation (⌃⌥⌘D) senza questo
# script; serve per generare tutto da riga di comando o in CI.

set -euo pipefail
cd "$(dirname "$0")/.."

# Assicura che il progetto e gli schemi siano allineati a project.yml.
command -v xcodegen >/dev/null || { echo "manca xcodegen: brew install xcodegen"; exit 1; }
xcodegen generate >/dev/null

DERIVED="DerivedData/docc"
OUT="DerivedData/docc-archives"
DEST="generic/platform=iOS"
PACKAGES=(EMMoney EMHardwareKit EMFiscalIT EMCheckout EMEpsonEPOS EMDesignSystem EMFloorPlanManager EMOrderTaking)

rm -rf "$OUT"; mkdir -p "$OUT"

echo "▸ EMCore"
Packages/EMCore/Scripts/generate-documentation.sh
cp -R Packages/EMCore/.build/documentation/EMCore.doccarchive "$OUT/"

for scheme in "${PACKAGES[@]}"; do
  echo "▸ $scheme"
  xcodebuild docbuild \
    -scheme "$scheme" \
    -destination "$DEST" \
    -derivedDataPath "$DERIVED" \
    -quiet
done

# Raccogli gli archivi prodotti in un'unica cartella.
find "$DERIVED" -name '*.doccarchive' -exec cp -R {} "$OUT/" \;

echo ""
echo "Documentazione generata in $OUT/:"
ls -1 "$OUT"

if [[ "${1:-}" == "--open" ]]; then
  open "$OUT"/*.doccarchive
fi
