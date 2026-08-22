#!/usr/bin/env bash

set -euo pipefail

PACKAGE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT_ROOT="$PACKAGE_ROOT/.build/documentation"
ARCHIVE="$OUTPUT_ROOT/EMCore.doccarchive"

cd "$PACKAGE_ROOT"

swift package dump-symbol-graph --skip-synthesized-members

rm -rf "$ARCHIVE"
mkdir -p "$OUTPUT_ROOT"

xcrun docc convert Documentation/EMCore.docc \
  --fallback-display-name EMCore \
  --fallback-bundle-identifier com.easymanager.EMCore \
  --fallback-bundle-version 0.1.0 \
  --additional-symbol-graph-dir .build/out/symbolgraph \
  --output-dir "$ARCHIVE"

echo "$ARCHIVE"
