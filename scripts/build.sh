#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Build vimXmac on macOS with Xcode.' >&2
  exit 1
fi
derived_data="$PWD/.build/xcode"
xcodebuild -project vimXmac.xcodeproj -scheme vimXmac -configuration Release \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$derived_data" build
built_app="$derived_data/Build/Products/Release/vimXmac.app"
[[ -x "$built_app/Contents/MacOS/vimXmac" ]]
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/.vimXmac.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/vimXmac.app"
ditto "$built_app" "$app"
plutil -lint "$app/Contents/Info.plist"
sign_identity="${VIMXMAC_SIGN_IDENTITY:-}"
if [[ -n "$sign_identity" ]]; then
  codesign --force --sign "$sign_identity" "$app"
fi
codesign --verify --strict "$app"
rm -rf dist/vimXmac.app
mv "$app" dist/vimXmac.app
printf '\nBuilt: %s/dist/vimXmac.app\n' "$PWD"
