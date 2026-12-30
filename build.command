#!/bin/zsh
set -eu
cd "$(dirname "$0")"
compiler="${LOVE:-lovec}"
if ! command -v "$compiler" >/dev/null; then
  echo "Set LOVE to the path of the Love Lens compiler wrapper."
  exit 1
fi
export BLOOD_CC="$PWD/clang-sonoma" MACOSX_DEPLOYMENT_TARGET=14.0
export BLOOD_JOBS="${BLOOD_JOBS:-4}"
base="${BUILD_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/love-browser.XXXXXX")}"
mkdir -p "$base"
export BLOOD_DB="${BLOOD_DB:-$base/db}" BLOOD_CACHE_DIR="${BLOOD_CACHE_DIR:-$base/cache}"
out="${OUTPUT_DIR:-$PWD/..}"
app="$base/Love Browser.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out"
cp Info.plist "$app/Contents/"
cp Love.icns LICENSE LICENSE-Love THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt "$app/Contents/Resources/"
"$compiler" build browser.main --offline --release --opt 3 -o "$app/Contents/MacOS/LoveBrowser"
mv "$app/Contents/MacOS/LoveBrowser.love-map.json" "$app/Contents/Resources/LoveBrowser.love-map.json"
otool -l "$app/Contents/MacOS/LoveBrowser" | grep -q "minos 14.0" || { echo "Sonoma deployment target unavailable"; exit 1; }
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/LoveBrowser" --version
ditto "$app" "$out/Love Browser.app"
codesign --verify --strict "$out/Love Browser.app"
