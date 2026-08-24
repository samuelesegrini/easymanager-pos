#!/bin/bash
# Tiene fatta la conversione del Piano 11.
#
# E' grep e non analisi statica, di proposito: costa niente, gira ovunque e
# prende esattamente le regressioni che ci interessano. Le eccezioni sono
# dichiarate in scripts/ui_allowlist.txt, un file per riga; l'allowlist nasce
# piena (tutto cio' che il Piano 11 deve ancora convertire) e si svuota task
# dopo task. Quando e' vuota, la conversione e' finita.
set -euo pipefail
cd "$(dirname "$0")/.."

ALLOWLIST="scripts/ui_allowlist.txt"
FALLITO=0

# I file da controllare: le view, escluso il design system stesso -- che i
# colori e il vetro li definisce, e' il suo mestiere.
#
# Niente `mapfile`: /bin/bash su macOS e' la 3.2 e non ce l'ha. Un file
# temporaneo e un `while read` funzionano ovunque.
ELENCO="$(mktemp)"
trap 'rm -f "$ELENCO"' EXIT
{
  find App -name "*.swift" -not -path "*/Tests/*"
  find Packages -path "*/Sources/*UI/*.swift" \
       -not -path "Packages/EMDesignSystem/*"
} | sort > "$ELENCO"

esente() {
  grep -qxF "$1" "$ALLOWLIST" 2>/dev/null
}

segnala() {
  echo "  $1:$2: $3" >&2
  FALLITO=1
}

while read -r file; do
  [ -z "$file" ] && continue
  esente "$file" && continue

  # 1. Nessun colore di sistema nominato: si nomina un ruolo, non una tinta.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "colore di sistema: usa EMPalette.accento(.ruolo) —${riga:0:60}"
  done < <(grep -nE '(Color\.|\.)(orange|blue|red|green|yellow|purple|pink|teal|indigo|mint|brown)\b' "$file" \
           | grep -vE '//|EMStatusRole|\.role' || true)

  # 2. Nessun euro scritto a mano: c'e' EMMoneyText.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "euro a mano: usa EMMoneyText(cents:) —${riga:0:60}"
  done < <(grep -n '€' "$file" | grep -v '//' || true)

  # 3. Il Liquid Glass sta in un posto solo, il tastierino. Il vetro prende il
  #    colore di cio' che ha sotto: un contrasto garantito non lo puo' promettere.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "glassEffect fuori da PinPadView —${riga:0:60}"
  done < <(grep -n 'glassEffect' "$file" | grep -v '//' || true)

  # 4. Niente opacita' su un colore di stato: da' un risultato diverso a seconda
  #    di cosa ha sotto, ed e' perche' al buio i riempimenti sparivano.
  while IFS=: read -r n riga; do
    [ -z "$n" ] && continue
    segnala "$file" "$n" "opacity su un colore: usa EMPalette.fondo(.ruolo) —${riga:0:60}"
  done < <(grep -nE '(Color|accento|fondo)[^)]*\.opacity\(' "$file" | grep -v '//' || true)
done < "$ELENCO"

# Un'allowlist che nomina file spariti mente: dice che c'e' debito dove non ce
# n'e' piu', e nasconde quello vero.
while read -r riga; do
  [ -z "$riga" ] && continue
  case "$riga" in \#*) continue ;; esac
  if [ ! -f "$riga" ]; then
    echo "  allowlist: '$riga' non esiste piu', togli la riga" >&2
    FALLITO=1
  fi
done < "$ALLOWLIST"

if [ "$FALLITO" -ne 0 ]; then
  echo "CHECK UI FALLITO" >&2
  exit 1
fi

RIMASTI=$(grep -cvE '^\s*(#|$)' "$ALLOWLIST" || true)
echo "CHECK UI OK (${RIMASTI} file ancora da convertire)"
