#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

failures=()

fail() {
  failures+=("$1")
}

if [[ ! -f Package.swift ]]; then
  fail "Package.swift must exist at the repository root"
fi

for release_file in README.md LICENSE CHANGELOG.md CONTRIBUTING.md SECURITY.md CODE_OF_CONDUCT.md; do
  if [[ ! -f "$release_file" ]]; then
    fail "required release file is missing: $release_file"
  fi
done

if [[ ! -f Fixtures/Consumers/Package.swift ]]; then
  fail "public consumer fixture manifest is missing"
fi

while IFS= read -r manifest; do
  fail "nested public manifest is forbidden: $manifest"
done < <(find Packages -mindepth 2 -maxdepth 2 -name Package.swift -print | sort)

for incubator_product in EMIntegrationsKit EMDeliverect EMTheFork EMGoogleReserve; do
  if [[ -f Package.swift ]] && rg -q "name: \"${incubator_product}\"" Package.swift; then
    fail "incubator product appears in the public manifest: ${incubator_product}"
  fi
  if [[ -d "Packages/${incubator_product}/Sources" || -d "Packages/${incubator_product}/Tests" ]]; then
    fail "incubator source still lives under Packages: ${incubator_product}"
  fi
done

if [[ -f Package.swift ]]; then
  manifest_dump="$(mktemp)"
  trap 'rm -f "$manifest_dump"' EXIT
  if ! swift package dump-package >"$manifest_dump"; then
    fail "root Package.swift does not parse"
  elif rg -qi 'supabase' "$manifest_dump"; then
    fail "root package dependency graph contains Supabase"
  fi
fi

headless_roots=(
  Packages/EMCheckout/Sources/EMCheckout
  Packages/EMFloorPlan/Sources/EMFloorPlan
  Packages/EMInventory/Sources/EMInventory
  Packages/EMKitchenDisplay/Sources/EMKitchenDisplay
  Packages/EMLoyalty/Sources/EMLoyalty
  Packages/EMOrderTaking/Sources/EMOrderTaking
  Packages/EMReservations/Sources/EMReservations
)

for source_root in "${headless_roots[@]}"; do
  [[ -d "$source_root" ]] || continue
  while IFS= read -r violation; do
    fail "forbidden headless import: ${violation}"
  done < <(
    rg -n '^(public |internal |package )?import (SwiftUI|EMDesignSystem|EMCoreDomain|EMFiscalIT|Supabase)$' \
      "$source_root" --glob '*.swift' || true
  )
done

while IFS= read -r violation; do
  fail "Epson vocabulary leaked into EMMoney: ${violation}"
done < <(
  rg -n -i 'epson|xml' Packages/EMMoney/Sources/EMMoney --glob '*.swift' || true
)

if ((${#failures[@]})); then
  printf 'PACKAGE ARCHITECTURE FAILED (%d)\n' "${#failures[@]}" >&2
  printf ' - %s\n' "${failures[@]}" >&2
  exit 1
fi

echo "PACKAGE ARCHITECTURE OK"
