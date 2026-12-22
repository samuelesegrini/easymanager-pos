#!/bin/bash
# I test di integrazione di EMCore contro il Supabase locale (`supabase start`),
# compilati in un container Linux: i runner macOS della CI non hanno Docker, e
# Supabase in locale senza Docker non parte.
#
# Su un Mac con Docker si puo' fare senza container:
#   EM_IT=1 swift test --package-path Packages/EMCore --filter EMCoreIntegrationTests
set -euo pipefail
cd "$(dirname "$0")/.."

docker run --rm --network host -e EM_IT=1 \
  -v "$PWD/Packages/EMCore:/EMCore:ro" "${EM_SWIFT_IMAGE:-swift:6.4}" bash -c '
    cp -r /EMCore /tmp/EMCore && cd /tmp/EMCore && rm -rf .build
    swift test --filter EMCoreIntegrationTests'
