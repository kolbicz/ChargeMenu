#!/bin/zsh
# Builds, signs and (optionally) installs ChargeMenu.app.
#   ./build.sh            -> build/ChargeMenu.app
#   ./build.sh install    -> also copies to /Applications and launches it
set -euo pipefail
cd "$(dirname "$0")"

APP=build/ChargeMenu.app
IDENTITY="${SIGN_IDENTITY:-Developer ID Application: Christoph Kolbicz (LPYXN7JAC8)}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
cp -R Resources "$APP/Contents/Resources"

xcrun swiftc -O -parse-as-library \
  -target arm64-apple-macos14 \
  Sources/*.swift -o build/ChargeMenu-arm64
xcrun swiftc -O -parse-as-library \
  -target x86_64-apple-macos14 \
  Sources/*.swift -o build/ChargeMenu-x86_64
lipo -create build/ChargeMenu-arm64 build/ChargeMenu-x86_64 -output "$APP/Contents/MacOS/ChargeMenu"
rm build/ChargeMenu-arm64 build/ChargeMenu-x86_64

codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  # killall rather than pkill: pkill's regex matching fails under some locales.
  killall ChargeMenu 2>/dev/null || true
  while pgrep -qx ChargeMenu 2>/dev/null; do sleep 0.2; done
  rm -rf /Applications/ChargeMenu.app
  cp -R "$APP" /Applications/
  open /Applications/ChargeMenu.app
  echo "Installed and launched /Applications/ChargeMenu.app"
fi
