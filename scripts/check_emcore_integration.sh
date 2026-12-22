#!/bin/bash
# I test di integrazione di EMCore contro il Supabase locale (`supabase start`),
# compilati in un container Linux: i runner macOS della CI non hanno Docker, e
# Supabase in locale senza Docker non parte.
#
# Su un Mac con Docker si puo' fare senza container:
#   EM_IT=1 swift test --package-path Packages/EMCore --no-parallel --filter EMCoreIntegrationTests
#
# Una prova per volta: usano le stesse postazioni del seed, e due suite che
# entrano insieme con il PIN sulla cassa si contendono l'unico turno aperto.
set -euo pipefail
cd "$(dirname "$0")/.."

docker run --rm --network host -e EM_IT=1 \
  -v "$PWD/Packages/EMCore:/EMCore:ro" "${EM_SWIFT_IMAGE:-swift:6.4}" bash -c '
    cp -r /EMCore /tmp/EMCore && cd /tmp/EMCore && rm -rf .build
    swift test --no-parallel --filter EMCoreIntegrationTests'
