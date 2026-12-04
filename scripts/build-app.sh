#!/usr/bin/env bash
# Builds Murmeli.app into build/ (release, Apple Silicon).
#
# Signing: set SIGN_IDENTITY to a codesigning identity (its name, part of it, or its SHA-1 hash) to keep macOS permissions
# (Microphone, Accessibility) across rebuilds. Without it, the first "Apple Development"
# identity in the keychain is used, or the app is signed ad hoc (SIGN_IDENTITY=- forces that).
#
# RELEASE=1 builds what scripts/make-release.sh ships: signed with a Developer ID with a secure
# timestamp, and carrying the public key of packaging/sparkle-public-key.txt, so it can update itself.
# Other builds have no key and never check for updates.
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Murmeli"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
CONFIGURATION="${CONFIGURATION:-release}"
RELEASE="${RELEASE:-0}"

# shellcheck source=scripts/signing.sh
source scripts/signing.sh
identity_hash=""
identity_name=""
if [ "${SIGN_IDENTITY:-}" = "-" ]; then
  :
elif [ -n "${SIGN_IDENTITY:-}" ]; then
  resolve_identity "$SIGN_IDENTITY"
else
  resolve_identity "Apple Development:" 2>/dev/null || true
fi
if [ "$RELEASE" = 1 ]; then
  case "$identity_name" in
    "Developer ID Application:"*) ;;
    *) echo "A release needs a Developer ID Application identity in SIGN_IDENTITY." >&2; exit 1 ;;
  esac
  if [ ! -s packaging/sparkle-public-key.txt ]; then
    echo "A release needs packaging/sparkle-public-key.txt (see docs/releasing.md)." >&2
    exit 1
  fi
fi

echo "==> Compiling ($CONFIGURATION)"
swift build -c "$CONFIGURATION" --arch arm64 --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp THIRD_PARTY_NOTICES.md LICENSE "$APP/Contents/Resources/"
cp -R LICENSES "$APP/Contents/Resources/LICENSES"
cp -R Resources/Primers "$APP/Contents/Resources/Primers"
# Translations: the string catalogs become <language>.lproj folders.
xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APP/Contents/Resources"
xcrun xcstringstool compile Resources/InfoPlist.xcstrings --output-directory "$APP/Contents/Resources"

# Sparkle, with its symlinks intact. Its XPC services are only for sandboxed apps, and Murmeli is not one.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/XPCServices"

# llama.cpp for rewriting by app (#38, D-30): the Apple Silicon slice only, without its headers.
LLAMA="$APP/Contents/Frameworks/llama.framework"
ditto --arch arm64 "$BIN_DIR/llama.framework" "$LLAMA"
rm -rf "$LLAMA/Headers" "$LLAMA/Modules" "$LLAMA/Versions/A/Headers" "$LLAMA/Versions/A/Modules"

if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [ -n "${BUILD_NUMBER:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
if [ "$RELEASE" = 1 ]; then
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $(tr -d '[:space:]' < packaging/sparkle-public-key.txt)" \
    "$APP/Contents/Info.plist"
fi

entitlements="Resources/Murmeli.entitlements"
identity="$identity_hash"
if [ -z "$identity" ]; then
  echo "==> Signing ad hoc (macOS asks for permissions again after each rebuild)"
  identity="-"
  timestamp="--timestamp=none"
  # Library validation only loads frameworks signed by the same team, and an ad hoc signature has none.
  entitlements="$BUILD_DIR/AdHoc.entitlements"
  cp Resources/Murmeli.entitlements "$entitlements"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$entitlements"
elif [ "$RELEASE" = 1 ]; then
  echo "==> Signing for release with $identity_name"
  timestamp="--timestamp"
else
  echo "==> Signing with $identity_name"
  timestamp="--timestamp=none"
fi

# Inside out, as Sparkle asks (no --deep, so each part keeps its own signature).
sign() { codesign --force --options runtime "$timestamp" --sign "$identity" "$@"; }
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign "$LLAMA"
sign --entitlements "$entitlements" "$APP"

codesign --verify --deep --strict "$APP"
echo "==> Built $APP"
