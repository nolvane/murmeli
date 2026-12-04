#!/usr/bin/env bash
# Local CI: the checks every change must pass.
# check-stages: quick merge release
# check-weight: light
#
#   quick    secret scan, build with warnings as errors, translations, unit tests, app bundle
#   merge    + end-to-end transcription in four languages (downloads the model once),
#            UI checks of settings, history and menu in five languages
#   release  + signature and bundle checks
set -euo pipefail

stage=merge
while [ $# -gt 0 ]; do
  case "$1" in
    --stage)
      case "${2-}" in quick | merge | release) stage=$2 ;; *) echo "unknown stage: ${2-}" >&2; exit 2 ;; esac
      shift 2 ;;
    *) echo "usage: check.sh [--stage quick|merge|release]" >&2; exit 2 ;;
  esac
done

cd "$(git rev-parse --show-toplevel)"
step() { printf '\n==> %s\n' "$1"; }
at_least() { case "$stage:$1" in *:quick | merge:merge | release:merge | release:release) return 0 ;; *) return 1 ;; esac; }
need() { command -v "$1" >/dev/null || { echo "Missing tool: $1 ($2)" >&2; exit 1; }; }

need gitleaks "brew install gitleaks"
need swift "install Xcode"

step "Secret scan"
gitleaks git --redact --no-banner

step "Build with warnings as errors"
# The compiler also lists every localizable string it sees, for the translation check. The folder is
# fixed so incremental builds keep the lists of files they do not recompile.
# It must be absolute: the compiler does not run in the package folder.
strings_dir="$PWD/.build/localized-strings"
mkdir -p "$strings_dir"
swift build -Xswiftc -warnings-as-errors \
  -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$strings_dir"

step "Translations (DE, FR, IT, ES)"
swift scripts/check-translations.swift Resources/Localizable.xcstrings "$strings_dir"

step "Unit tests"
swift test

step "App bundle"
./scripts/build-app.sh

if at_least merge; then
  step "End-to-end transcription (EN, DE, FR, IT, dictionary)"
  ./scripts/test-transcription.sh

  step "End-to-end rewriting (DE, FR, IT, EN)"
  ./scripts/test-rewriting.sh

  step "UI checks (EN, DE, FR, IT, ES)"
  ./scripts/test-ui.sh
fi

if at_least release; then
  step "Release checks"
  plutil -lint Resources/Info.plist
  codesign --verify --deep --strict --verbose=1 build/Murmeli.app
  codesign -d --entitlements - build/Murmeli.app 2>/dev/null | grep -q "com.apple.security.device.audio-input"
  test -f build/Murmeli.app/Contents/Resources/AppIcon.icns
  test -f build/Murmeli.app/Contents/Resources/THIRD_PARTY_NOTICES.md
  # llama.cpp (#38): embedded, signed on its own, Apple Silicon only.
  codesign --verify --strict build/Murmeli.app/Contents/Frameworks/llama.framework
  test "$(lipo -archs build/Murmeli.app/Contents/Frameworks/llama.framework/Versions/A/llama)" = arm64
  for language in en de fr it es; do
    test -f "build/Murmeli.app/Contents/Resources/$language.lproj/InfoPlist.strings"
  done
  # The app ships to everyone: no path of the Mac it was built on, which names the account.
  scripts/check-build-paths.sh build/Murmeli.app/Contents/MacOS/Murmeli
fi

printf '\nAll checks passed (%s)\n' "$stage"
