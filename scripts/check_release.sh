#!/bin/bash
# Compila l'app come per pubblicarla, senza firma e con un indirizzo finto, e
# controlla quello che Apple rifiuterebbe al caricamento. Non carica niente.
set -euo pipefail
cd "$(dirname "$0")/.."

CARTELLA="$(mktemp -d)"
trap 'rm -rf "$CARTELLA"' EXIT
xcodegen generate >/dev/null
if ! xcodebuild archive -project EasyManager.xcodeproj -scheme EasyManager \
    -destination 'generic/platform=iOS' -archivePath "$CARTELLA/app.xcarchive" \
    CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION=7 \
    EM_SUPABASE_URL=https://prova.supabase.co EM_SUPABASE_ANON_KEY=sb_publishable_prova \
    EM_PROVA_SUPABASE_URL=https://revisione.supabase.co EM_PROVA_SUPABASE_ANON_KEY=sb_publishable_revisione \
    > "$CARTELLA/log" 2>&1; then
  grep -E "error:" "$CARTELLA/log" | sort -u >&2 || tail -40 "$CARTELLA/log" >&2
  echo "FAIL: l'app non si compila per la pubblicazione" >&2; exit 1
fi

APP="$CARTELLA/app.xcarchive/Products/Applications/EasyManager.app"
WIDGET="$(ls -d "$APP"/PlugIns/*.appex)"
valore() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist" 2>/dev/null || true; }
atteso() {  # atteso <valore> <cartella> <chiave>
  local trovato; trovato="$(valore "$2" "$3")"
  [ "$trovato" = "$1" ] || { echo "FAIL: $3 in $(basename "$2"): atteso «$1», trovato «$trovato»" >&2; exit 1; }
}
atteso https://prova.supabase.co "$APP" EMSupabaseURL
atteso sb_publishable_prova "$APP" EMSupabaseAnonKey
atteso https://revisione.supabase.co "$APP" EMProvaSupabaseURL
atteso sb_publishable_revisione "$APP" EMProvaSupabaseAnonKey
atteso false "$APP" ITSAppUsesNonExemptEncryption
atteso AppIcon "$APP" CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName
for cartella in "$APP" "$WIDGET"; do
  atteso 7 "$cartella" CFBundleVersion
  atteso "$(valore "$APP" CFBundleShortVersionString)" "$cartella" CFBundleShortVersionString
  [ -f "$cartella/PrivacyInfo.xcprivacy" ] \
    || { echo "FAIL: manca PrivacyInfo.xcprivacy in $(basename "$cartella")" >&2; exit 1; }
done
[ "$(valore "$APP" UISupportedInterfaceOrientations~ipad | grep -c UIInterfaceOrientation)" = "4" ] \
  || { echo "FAIL: su iPad servono tutti gli orientamenti" >&2; exit 1; }
echo "RELEASE OK"
