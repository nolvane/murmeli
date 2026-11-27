#!/usr/bin/env bash
# Builds Murmeli.app into build/ (release, Apple Silicon).
#
# Signing: set SIGN_IDENTITY to a codesigning identity to keep macOS permissions
# (Microphone, Accessibility) across rebuilds. Without it, the first "Apple Development"
# identity in the keychain is used, or the app is signed ad hoc.
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Murmeli"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
CONFIGURATION="${CONFIGURATION:-release}"

echo "==> Compiling ($CONFIGURATION)"
swift build -c "$CONFIGURATION" --arch arm64 --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp THIRD_PARTY_NOTICES.md LICENSE "$APP/Contents/Resources/"
cp -R LICENSES "$APP/Contents/Resources/LICENSES"
cp -R Resources/Primers "$APP/Contents/Resources/Primers"
# Translations: the string catalogs become <language>.lproj folders.
xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APP/Contents/Resources"
xcrun xcstringstool compile Resources/InfoPlist.xcstrings --output-directory "$APP/Contents/Resources"

if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi

identity="${SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1)"
fi

if [ -n "$identity" ]; then
  echo "==> Signing with $identity"
  codesign --force --options runtime --timestamp=none \
    --entitlements Resources/Murmeli.entitlements --sign "$identity" "$APP"
else
  echo "==> Signing ad hoc (macOS asks for permissions again after each rebuild)"
  codesign --force --options runtime \
    --entitlements Resources/Murmeli.entitlements --sign - "$APP"
fi

codesign --verify --strict "$APP"
echo "==> Built $APP"
