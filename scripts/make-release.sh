#!/usr/bin/env bash
# Builds a release of Murmeli into dist/: the app signed with a Developer ID and notarized, inside a
# signed and notarized disk image, the Sparkle appcast for it and the Homebrew cask. Publishes nothing.
#
# Usage: scripts/make-release.sh <version> [release-notes.md]
#        scripts/make-release.sh --test <version>
#
# A version that already has a tag is refused, on this Mac or on GitHub, and so is a keychain without the key Murmeli checks
# updates against (#288): set the next version in Resources/Info.plist before the first build after a release.
#
# --test builds the disk image with the development signature, without notarization, appcast or update
# key, to check the packaging on a Mac without a Developer ID. Its disk image is not for publishing.
#
# A release needs, once per Mac (docs/releasing.md):
#   - a "Developer ID Application" certificate in the keychain
#   - notarization credentials saved with `xcrun notarytool store-credentials murmeli-notary`, by default
#     in the keychain notarytool picks; NOTARY_PROFILE names another profile, NOTARY_KEYCHAIN (an absolute
#     path) a keychain file made for it, which is the lasting way (docs/releasing.md)
#   - Sparkle's private key in the keychain, its public key in packaging/sparkle-public-key.txt
set -euo pipefail
cd "$(dirname "$0")/.."

test_build=0
if [ "${1-}" = "--test" ]; then
  test_build=1
  shift
fi
version="${1-}"
notes="${2-}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: scripts/make-release.sh [--test] <version like 1.2.3> [release-notes.md]" >&2
  exit 2
fi
plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
if [ "$test_build" = 0 ] && [ "$version" != "$plist_version" ]; then
  echo "Resources/Info.plist says $plist_version: set the version there first (CLAUDE.md, Releasing)." >&2
  exit 2
fi
if [ -n "$notes" ] && [ ! -f "$notes" ]; then
  echo "No release notes at $notes" >&2
  exit 2
fi

REPO="nolvane/murmeli"
NOTARY_PROFILE="${NOTARY_PROFILE:-murmeli-notary}"
# shellcheck source=scripts/notary.sh
source scripts/notary.sh
# shellcheck source=scripts/release-guards.sh
source scripts/release-guards.sh
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
DIST="dist"
UPDATES="$DIST/updates"  # Sparkle's archive folder: the latest disk image and appcast.xml
dmg_name="Murmeli-$version.dmg"
build_number="$(git rev-list --count HEAD)"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [ "$test_build" = 1 ]; then
  UPDATES="$DIST/test"
  mkdir -p "$UPDATES"
  echo "==> Test build $version ($build_number), not for publishing"
  TOOLS=0 VERSION="$version" BUILD_NUMBER="$build_number" scripts/build-app.sh
else
  check_version_is_new "$version" || exit 1
  # shellcheck source=scripts/signing.sh
  source scripts/signing.sh
  if ! resolve_identity "${SIGN_IDENTITY:-Developer ID Application:}" 2>/dev/null; then
    echo "No Developer ID Application certificate in the keychain (docs/releasing.md)." >&2
    exit 1
  fi
  identity="$identity_hash"
  check_notary_credentials || exit 1
  if [ -n "$(git status --porcelain)" ]; then
    echo "Commit everything first: a release is built from a clean checkout." >&2
    exit 1
  fi
  mkdir -p "$UPDATES"
  echo "==> Release $version ($build_number), signed by $identity_name"
  RELEASE=1 VERSION="$version" BUILD_NUMBER="$build_number" SIGN_IDENTITY="$identity" scripts/build-app.sh
  # The build may have fetched Sparkle's tools; before anything goes to Apple.
  check_update_key build/Murmeli.app "$SPARKLE_BIN/generate_keys" || exit 1
fi

# Sends a file to Apple's notary service, waits for the verdict and staples the ticket to it.
notarize() {
  local file="$1" upload="$1" result="$work/notary.json"
  if [ -d "$file" ]; then
    upload="$work/$(basename "$file").zip"
    ditto -c -k --keepParent "$file" "$upload"
  fi
  xcrun notarytool submit "$upload" "${notary_args[@]}" --wait --output-format json > "$result"
  if [ "$(plutil -extract status raw "$result")" != "Accepted" ]; then
    echo "Notarization of $file failed. Details:" >&2
    xcrun notarytool log "$(plutil -extract id raw "$result")" "${notary_args[@]}" >&2
    exit 1
  fi
  xcrun stapler staple "$file"
}

scripts/check-build-paths.sh build/Murmeli.app/Contents/MacOS/Murmeli

if [ "$test_build" = 0 ]; then
  echo "==> Notarizing the app"
  notarize build/Murmeli.app
fi

echo "==> Making $dmg_name"
mkdir "$work/dmg"
ditto build/Murmeli.app "$work/dmg/Murmeli.app"
ln -s /Applications "$work/dmg/Applications"
rm -f "$UPDATES/$dmg_name"
# Newer macOS replaces `hdiutil create` with `diskutil image`; older Macs only have hdiutil.
if diskutil image create from --help > /dev/null 2>&1; then
  diskutil image create from --format ULFO --volumeName Murmeli "$work/dmg" "$UPDATES/$dmg_name" > /dev/null
else
  hdiutil create -quiet -volname "Murmeli" -srcfolder "$work/dmg" -format ULFO "$UPDATES/$dmg_name"
fi

if [ "$test_build" = 0 ]; then
  codesign --force --timestamp --sign "$identity" "$UPDATES/$dmg_name"
  echo "==> Notarizing the disk image"
  notarize "$UPDATES/$dmg_name"

  echo "==> Checking what Gatekeeper sees"
  spctl --assess --type execute --verbose build/Murmeli.app
  spctl --assess --type open --context context:primary-signature --verbose "$UPDATES/$dmg_name"
  xcrun stapler validate "$UPDATES/$dmg_name"

  echo "==> Writing the appcast"
  if [ -n "$notes" ]; then cp "$notes" "$UPDATES/Murmeli-$version.md"; fi
  # Only the latest version stays in the feed: each one lives in its own GitHub release.
  "$SPARKLE_BIN/generate_appcast" \
    --download-url-prefix "https://github.com/$REPO/releases/download/v$version/" \
    --link "https://github.com/$REPO" \
    --maximum-versions 1 --maximum-deltas 0 --embed-release-notes \
    "$UPDATES"
fi

echo "==> Writing the Homebrew cask"
sha="$(shasum -a 256 "$UPDATES/$dmg_name" | cut -d ' ' -f 1)"
cask="$DIST/murmeli.rb"
if [ "$test_build" = 1 ]; then cask="$UPDATES/murmeli.rb"; fi
# The finished cask leaves out the template's opening comment.
sed -e '1,/^cask /{/^#/d;}' -e "s/@VERSION@/$version/" -e "s/@SHA256@/$sha/" packaging/homebrew/murmeli.rb > "$cask"

echo
if [ "$test_build" = 1 ]; then
  echo "Test build in $UPDATES (development signature, not notarized, not for publishing)."
else
  echo "Release $version is ready. Nothing is published yet:"
  echo "  $UPDATES/$dmg_name and $UPDATES/appcast.xml -> assets of GitHub release v$version in $REPO"
  echo "  $cask -> Casks/murmeli.rb in nolvane/homebrew-tap"
fi
