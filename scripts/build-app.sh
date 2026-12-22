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
#
# TEST_HOOKS=1 builds the test build of the end-to-end dictation test (#45, D-28) into build/test/: compiled
# with MURMELI_TEST_HOOKS in its own scratch path, bundle identifier io.github.nolvane.murmeli.test and the
# name "Murmeli Test", so its permissions and settings never touch an installed copy. It needs a stable
# signature (Apple Development or Developer ID); ad hoc would lose the Accessibility grant on every rebuild.
# Next to it, "Murmeli Test Keys.app" sends the test's keystrokes.
#
# TOOLS=1 builds the same app with the command-line tools and UI checks (D-154) into build/tools/, for the scripts that test
# with them; the app that ships has none, which every build checks in its binary.
#
# UPDATE_TEST=1 builds "Murmeli Update Test" for the update check (#97, D-43) into OUTPUT_DIR: the test build's
# binary, bundle identifier io.github.nolvane.murmeli.updatetest, VERSION and BUILD_NUMBER, the feed
# UPDATE_FEED_URL (only http://127.0.0.1:<port>/…) and the public key in the file UPDATE_PUBLIC_KEY, which must not
# be the release key. Everything else (Sparkle, signing order, entitlements, Info.plist) as the app that ships.
set -euo pipefail

cd "$(dirname "$0")/.."
APP_NAME="Murmeli"
BUILD_DIR="build"
CONFIGURATION="${CONFIGURATION:-release}"
RELEASE="${RELEASE:-0}"
TEST_HOOKS="${TEST_HOOKS:-0}"
UPDATE_TEST="${UPDATE_TEST:-0}"
TOOLS="${TOOLS:-0}"
if [ "$TOOLS" = 1 ]; then
  if [ "$RELEASE" = 1 ] || [ "$TEST_HOOKS" = 1 ] || [ "$UPDATE_TEST" = 1 ]; then
    echo "TOOLS=1 is a build of its own: never with RELEASE=1, TEST_HOOKS=1 or UPDATE_TEST=1." >&2
    exit 1
  fi
  BUILD_DIR="build/tools"
fi
# Read by Package.swift, and set here so one left in the shell never reaches the app that ships.
export MURMELI_TOOLS="$TOOLS"
if [ "$UPDATE_TEST" = 1 ]; then
  if [ "$RELEASE" = 1 ]; then
    echo "UPDATE_TEST=1 and RELEASE=1 together: the update test build never ships." >&2
    exit 1
  fi
  for name in OUTPUT_DIR VERSION BUILD_NUMBER UPDATE_FEED_URL UPDATE_PUBLIC_KEY; do
    [ -n "${!name:-}" ] || { echo "UPDATE_TEST=1 needs $name." >&2; exit 1; }
  done
  [[ "$UPDATE_FEED_URL" =~ ^http://127\.0\.0\.1:[0-9]+/ ]] || { echo "The update test's feed must be on http://127.0.0.1." >&2; exit 1; }
  update_key="$(tr -d '[:space:]' < "$UPDATE_PUBLIC_KEY")"
  [ -n "$update_key" ] || { echo "UPDATE_PUBLIC_KEY is empty." >&2; exit 1; }
  if [ -s packaging/sparkle-public-key.txt ] && [ "$update_key" = "$(tr -d '[:space:]' < packaging/sparkle-public-key.txt)" ]; then
    echo "The update test must not use the release key." >&2
    exit 1
  fi
  TEST_HOOKS=1
fi
swift_flags=()
if [ "$TEST_HOOKS" = 1 ]; then
  if [ "$RELEASE" = 1 ]; then
    echo "TEST_HOOKS=1 and RELEASE=1 together: a release never contains the test hooks." >&2
    exit 1
  fi
  BUILD_DIR="build/test"
  swift_flags=(--scratch-path .build/test-hooks -Xswiftc -DMURMELI_TEST_HOOKS)
fi
if [ "$UPDATE_TEST" = 1 ]; then BUILD_DIR="$OUTPUT_DIR"; fi
APP="$BUILD_DIR/$APP_NAME.app"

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
  if [ "$TEST_HOOKS" = 1 ] && [ -z "$identity_hash" ]; then
    resolve_identity "Developer ID Application:" 2>/dev/null || true
  fi
fi
if [ "$TEST_HOOKS" = 1 ] && [ -z "$identity_hash" ]; then
  echo "The test build needs a stable signature: an Apple Development or Developer ID identity in the keychain," >&2
  echo "or SIGN_IDENTITY. Signed ad hoc, macOS would forget its Accessibility access after every rebuild." >&2
  exit 1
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
swift build -c "$CONFIGURATION" --arch arm64 --product "$APP_NAME" ${swift_flags[@]+"${swift_flags[@]}"}
BIN_DIR="$(swift build -c "$CONFIGURATION" --arch arm64 --show-bin-path ${swift_flags[@]+"${swift_flags[@]}"})"

scripts/check-tools-marker.sh "$BIN_DIR/$APP_NAME" "$TOOLS"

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
# The accent color, Murmeli indigo (#157, D-70): Info.plist names it (NSAccentColorName), so macOS shows it while
# the person keeps the default accent, and their own color when they picked one in System Settings.
ASSETS_TMP="$(mktemp -d)"
xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 14.0 --output-format human-readable-text --notices --warnings --errors \
  --output-partial-info-plist "$ASSETS_TMP/assets.plist" >"$ASSETS_TMP/actool.log" \
  || { cat "$ASSETS_TMP/actool.log" >&2; exit 1; }
grep -q ": error: " "$ASSETS_TMP/actool.log" && { cat "$ASSETS_TMP/actool.log" >&2; exit 1; }
rm -rf "$ASSETS_TMP"
[ -f "$APP/Contents/Resources/Assets.car" ] || { echo "actool made no Assets.car" >&2; exit 1; }
# Finder's "Transcribe with Murmeli" in every language (#117, D-78).
xcrun xcstringstool compile Resources/ServicesMenu.xcstrings --output-directory "$APP/Contents/Resources"

# Sparkle, with its symlinks intact. Its XPC services are only for sandboxed apps, and Murmeli is not one.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$SPARKLE"
rm -rf "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/XPCServices"

# llama.cpp for rewriting by app (#38, D-30): the Apple Silicon slice only, without its headers.
LLAMA="$APP/Contents/Frameworks/llama.framework"
ditto --arch arm64 "$BIN_DIR/llama.framework" "$LLAMA"
rm -rf "$LLAMA/Headers" "$LLAMA/Modules" "$LLAMA/Versions/A/Headers" "$LLAMA/Versions/A/Modules"

if [ "$UPDATE_TEST" = 1 ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier io.github.nolvane.murmeli.updatetest" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName Murmeli Update Test" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Murmeli Update Test" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :SUFeedURL $UPDATE_FEED_URL" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $update_key" "$APP/Contents/Info.plist"
elif [ "$TEST_HOOKS" = 1 ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier io.github.nolvane.murmeli.test" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName Murmeli Test" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleDisplayName" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Murmeli Test" "$APP/Contents/Info.plist"
fi
if [ "$UPDATE_TEST" = 1 ] || [ "$TEST_HOOKS" = 1 ] || [ "$TOOLS" = 1 ]; then
  # Test and tools builds offer no Finder entry and no Open With, so Finder never hands them a file (#117, D-78).
  /usr/libexec/PlistBuddy -c "Delete :NSServices" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleDocumentTypes" "$APP/Contents/Info.plist"
fi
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

if [ "$TEST_HOOKS" = 1 ] && [ "$UPDATE_TEST" != 1 ]; then
  # The end-to-end test's keystrokes come from a signed app of their own, launched through LaunchServices, so
  # macOS asks it for the Accessibility grant, which then outlives rebuilds and updates of whatever runs the
  # checks (#45, D-28).
  KEYS="$BUILD_DIR/Murmeli Test Keys.app"
  rm -rf "$KEYS"
  mkdir -p "$KEYS/Contents/MacOS"
  swiftc -O scripts/test-dictation-helper.swift -o "$KEYS/Contents/MacOS/murmeli-test-keys"
  cat >"$KEYS/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>murmeli-test-keys</string>
  <key>CFBundleIdentifier</key><string>io.github.nolvane.murmeli.test.keys</string>
  <key>CFBundleName</key><string>Murmeli Test Keys</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
  sign "$KEYS"
  codesign --verify --strict "$KEYS"
  echo "==> Built $KEYS"
fi
