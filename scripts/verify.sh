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
  ./scripts/check_database.sh
  echo "== Edge Functions =="
  ./scripts/check_edge_functions.sh
  ./scripts/check_postazioni_edge.sh
  ./scripts/check_pagamenti_online.sh
  echo "== EMCore integration =="
  EM_IT=1 swift test --package-path Packages/EMCore --no-parallel --filter EMCoreIntegrationTests
fi

echo "== Diff hygiene =="
git diff --check

echo "VERIFY OK"
