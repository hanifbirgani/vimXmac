#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then echo 'Run this script on macOS.' >&2; exit 1; fi
if pgrep -x vimXmac >/dev/null 2>&1; then
  echo 'Quit vimXmac from its menu bar icon before installing.' >&2
  exit 1
fi
./scripts/build.sh
mkdir -p "$HOME/Applications" "$HOME/.config/vimXmac"
app="$HOME/Applications/vimXmac.app"
# Stage the fully built app and preserve the previous version if the copy fails.
stage="$(mktemp -d "$HOME/Applications/.vimXmac.XXXXXX")"
cleanup() {
  if [[ -e "$stage/previous.app" && ! -e "$app" ]]; then
    mv "$stage/previous.app" "$app" || {
      printf 'Previous app preserved at %s/previous.app\n' "$stage" >&2
      return 1
    }
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
ditto dist/vimXmac.app "$stage/vimXmac.app"
if [[ ! -e "$HOME/.config/vimXmac/config.toml" ]]; then
  cp -n Resources/config.toml "$HOME/.config/vimXmac/config.toml"
fi
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$stage/vimXmac.app" "$app"
open "$app"
printf '\nInstalled: %s\nConfiguration: %s/.config/vimXmac/config.toml\n' "$app" "$HOME"
