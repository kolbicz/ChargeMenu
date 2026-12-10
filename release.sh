#!/bin/zsh
# Builds a signed, notarized build/ChargeMenu.dmg for a GitHub release.
#   ./release.sh           -> build, notarize and staple the disk image
#   ./release.sh upload    -> also attach it to the GitHub release v<version>
#
# One-time setup on this Mac:
#   1. A "Developer ID Application" certificate in the keychain
#      (Xcode > Settings > Accounts > Manage Certificates, or import the .p12).
#   2. Notarization credentials stored in the keychain:
#        xcrun notarytool store-credentials ChargeMenu-notary --apple-id <apple id> --team-id <team id>
set -euo pipefail
cd "$(dirname "$0")"

APP=build/ChargeMenu.app
DMG=build/ChargeMenu.dmg
PROFILE="${NOTARY_PROFILE:-ChargeMenu-notary}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)

./build.sh

# Notarization only accepts Developer ID signatures; stop early with a clear message otherwise.
IDENTITY=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application.*\)$/\1/p' | head -1)
if [[ -z "$IDENTITY" ]]; then
  echo "error: $APP is not signed with a Developer ID Application certificate." >&2
  exit 1
fi
# Sign the disk image with the same identity as the app (SIGN_IDENTITY may be a certificate hash).
IDENTITY="${SIGN_IDENTITY:-$IDENTITY}"

# Disk image with the app and a shortcut to /Applications for drag-and-drop install.
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "ChargeMenu $VERSION" -srcfolder "$STAGE" -format UDZO -ov "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
echo "Notarized $DMG"

if [[ "${1:-}" == "upload" ]]; then
  gh release upload "v$VERSION" "$DMG" --clobber
  echo "Uploaded to release v$VERSION"
fi
