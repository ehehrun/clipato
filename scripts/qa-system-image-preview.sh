#!/bin/zsh
set -euo pipefail

if [[ "${1:-}" != "--run-native" ]]; then
  print -u2 'Usage: scripts/qa-system-image-preview.sh --run-native'
  print -u2 'Briefly activates the test process and opens macOS Quick Look with two generated PNG files. Checks file order, dismissal and reopening, then restores the previous app. No screenshots or simulated input.'
  exit 2
fi

cd "$(dirname "$0")/.."
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 CLIPATO_NATIVE_PREVIEW_QA=1 \
  ./scripts/test.sh -c release --disable-swift-testing \
  --filter NativeImagePreviewIntegrationTests
