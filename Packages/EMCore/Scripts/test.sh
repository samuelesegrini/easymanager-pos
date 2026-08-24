#!/usr/bin/env bash
set -euo pipefail

package_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$package_root"

# Keep deterministic, external-consumer, and opt-in live gates explicit.
if (( $# > 0 )); then
    swift test "$@"
    exit 0
fi

swift test --filter '^EMCoreTests\.'
swift test --filter '^EMCorePublicInterfaceTests\.'
swift test --filter '^EMCoreIntegrationTests\.'
