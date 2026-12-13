#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for script in scripts/*.sh; do bash -n "$script"; done
xcodebuild -project vimXmac.xcodeproj -scheme vimXmac \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$PWD/.build/xcode" test
./scripts/build.sh
