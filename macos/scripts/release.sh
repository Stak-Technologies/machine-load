#!/bin/sh
# Builds a Developer ID-signed, notarized MachineLoad.app and attaches it to a draft GitHub Release.
# Usage: macos/scripts/release.sh 0.1.0
# One-time setup: a "Developer ID Application" certificate in the login keychain, and
#   xcrun notarytool store-credentials machine-load-notary --apple-id <id> --team-id BUJP265MBU
set -e
VERSION="$1"
[ -n "$VERSION" ] || { echo "usage: $0 <version>" >&2; exit 1; }
TEAM=BUJP265MBU
PROFILE=machine-load-notary
TAG="macos-v$VERSION"

security find-identity -v -p codesigning | grep -q "Developer ID Application:.*($TEAM)" ||
  { echo "No Developer ID Application certificate for team $TEAM in the keychain." >&2; exit 1; }

cd "$(dirname "$0")/.."
OUT="build/release-$VERSION"
rm -rf "$OUT"

xcodebuild -project MachineLoad.xcodeproj -scheme MachineLoad -configuration Release -derivedDataPath "$OUT/derived" \
  MARKETING_VERSION="$VERSION" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS=--timestamp CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build

APP="$OUT/MachineLoad.app"
cp -R "$OUT/derived/Build/Products/Release/MachineLoad.app" "$APP"
ZIP="$OUT/MachineLoad-$VERSION.zip"

ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
# Re-zip so the download carries the stapled ticket and opens offline without a Gatekeeper lookup.
rm "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl --assess --type execute -vv "$APP"

gh release create "$TAG" "$ZIP" --draft --title "Machine Load for Mac $VERSION" \
  --notes "Menu bar app for machine-load. Unzip, move MachineLoad.app to Applications and open it. Needs macOS 14+ and the machine-load Claude Code mod installed."
echo "Draft release $TAG created. Publish it on GitHub when ready."
