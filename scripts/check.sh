#!/usr/bin/env bash
# Local CI: the checks every change must pass.
# check-stages: quick merge release
# check-weight: light
#
#   quick    secret scan, build with warnings as errors, translations, unit tests, the release script's
#            notarization check (fake notarytool), its version and update key stops (stand-ins), the time limit on `say` (stand-in say), the installed
#            Murmeli check (stand-in apps), app bundle
#   merge    + end-to-end transcription in five languages (downloads the model once), screen words,
#            UI checks of settings, history and menu in five languages, the test build compiles
#   release  + signature and bundle checks, no test hooks in the app, the end-to-end dictation test, the
#            restore of a minimized window from the Dock and the first start from a local model mirror
#            (needs an unlocked screen, the installed Murmeli quit and the one-time setup in docs/releasing.md)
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

# The release stage's end-to-end checks refuse to start while the installed Murmeli runs; say so before the quick
# and merge stages instead of after them (#258, D-131).
if [ "$stage" = release ]; then
  # shellcheck source=scripts/owner-app.sh
  source scripts/owner-app.sh
  if owner_app_running; then
    echo "The release stage needs the installed Murmeli quit: $OWNER_APP_QUIT" >&2
    exit 1
  fi
fi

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
# With the command-line tools and UI checks (D-154), so their code is checked too; the app bundle below is built without them.
MURMELI_TOOLS=1 swift build -Xswiftc -warnings-as-errors \
  -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$strings_dir"

step "Translations (DE, FR, IT, ES)"
swift scripts/check-translations.swift Resources/Localizable.xcstrings "$strings_dir"

step "Unit tests"
MURMELI_TOOLS=1 swift test

step "Notarization check of the release script"
./scripts/test-notary.sh

step "Version and update key stops of the release script (stand-ins)"
./scripts/test-release-guards.sh

step "Time limit on say (stand-in say)"
./scripts/test-voices.sh

step "Installed Murmeli check (stand-in apps)"
./scripts/test-owner-app.sh

step "App bundle"
# TOOLS=0, so one left in the shell doesn't leave an older build here.
TOOLS=0 ./scripts/build-app.sh
# The app takes no commands (D-154). In a throwaway home and stopped after 10 s: if it did start, it would not be with your data.
home="$(mktemp -d)"
status=0
CFFIXED_USER_HOME="$home" perl -e 'alarm 10; exec @ARGV' build/Murmeli.app/Contents/MacOS/Murmeli transcribe none.wav 2>/dev/null || status=$?
rm -r "$home"
[ "$status" = 64 ] || { echo "The app ended a command with status $status instead of refusing it (64)." >&2; exit 1; }

if at_least merge; then
  step "Tools build (the app with its command-line tools and UI checks)"
  TOOLS=1 ./scripts/build-app.sh

  step "End-to-end transcription (EN, DE, FR, IT, ES, dictionary, screen words)"
  ./scripts/test-transcription.sh

  step "End-to-end rewriting (DE, FR, IT, EN)"
  ./scripts/test-rewriting.sh

  step "End-to-end translation (DE, FR, IT, EN, every pair)"
  ./scripts/test-translation.sh

  step "UI checks (EN, DE, FR, IT, ES)"
  ./scripts/test-ui.sh

  # The test hooks are never in the normal build, so compile them here (#45): they cannot break unnoticed
  # between releases.
  step "Test build (end-to-end dictation)"
  swift build -c release --arch arm64 --product Murmeli --scratch-path .build/test-hooks \
    -Xswiftc -warnings-as-errors -Xswiftc -DMURMELI_TEST_HOOKS
  # The test's helpers too, which only the release stage builds and runs.
  for helper in scripts/test-dictation-helper.swift scripts/dictation-target.swift; do
    swiftc -typecheck -warnings-as-errors "$helper"
  done
fi

if at_least release; then
  step "Release checks"
  plutil -lint Resources/Info.plist
  codesign --verify --deep --strict --verbose=1 build/Murmeli.app
  codesign -d --entitlements - build/Murmeli.app 2>/dev/null | grep -q "com.apple.security.device.audio-input"
  test -f build/Murmeli.app/Contents/Resources/AppIcon.icns
  # The accent color (#157, D-70): compiled into the app and named in its Info.plist.
  test -f build/Murmeli.app/Contents/Resources/Assets.car
  test "$(/usr/libexec/PlistBuddy -c 'Print :NSAccentColorName' build/Murmeli.app/Contents/Info.plist)" = AccentColor
  test -f build/Murmeli.app/Contents/Resources/THIRD_PARTY_NOTICES.md
  # The daily update check is on by default (#82, D-39); updates are never installed without the user.
  test "$(/usr/libexec/PlistBuddy -c 'Print :SUEnableAutomaticChecks' build/Murmeli.app/Contents/Info.plist)" = true
  test "$(/usr/libexec/PlistBuddy -c 'Print :SUAllowsPackageUpdates' build/Murmeli.app/Contents/Info.plist)" = false
  if /usr/libexec/PlistBuddy -c 'Print :SUAutomaticallyUpdate' build/Murmeli.app/Contents/Info.plist >/dev/null 2>&1; then
    echo "SUAutomaticallyUpdate is set: updates must wait for the user (D-39)" >&2
    exit 1
  fi
  # The app's feed is the one in Resources/Info.plist, and its key, if any, the release key (#97, D-16): nothing
  # of the update test's build reaches it.
  test "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' build/Murmeli.app/Contents/Info.plist)" \
    = "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' Resources/Info.plist)"
  if key=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' build/Murmeli.app/Contents/Info.plist 2>/dev/null); then
    test "$key" = "$(tr -d '[:space:]' < packaging/sparkle-public-key.txt)"
  fi
  test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' build/Murmeli.app/Contents/Info.plist)" = io.github.nolvane.murmeli
  # llama.cpp (#38): embedded, signed on its own, Apple Silicon only.
  codesign --verify --strict build/Murmeli.app/Contents/Frameworks/llama.framework
  test "$(lipo -archs build/Murmeli.app/Contents/Frameworks/llama.framework/Versions/A/llama)" = arm64
  for language in en de fr it es; do
    test -f "build/Murmeli.app/Contents/Resources/$language.lproj/InfoPlist.strings"
  done
  # The app ships to everyone: no path of the Mac it was built on, which names the account.
  scripts/check-build-paths.sh build/Murmeli.app/Contents/MacOS/Murmeli

  step "End-to-end dictation (push-to-talk, hands-free)"
  TEST_HOOKS=1 ./scripts/build-app.sh
  # The marker is in the test build and never in the app that ships (#45, D-28).
  if ! strings build/test/Murmeli.app/Contents/MacOS/Murmeli | grep -c MURMELI_TEST_HOOKS_ACTIVE >/dev/null; then
    echo "build/test/Murmeli.app has no test hooks marker, so the check below would prove nothing" >&2
    exit 1
  fi
  if strings build/Murmeli.app/Contents/MacOS/Murmeli | grep -c MURMELI_TEST_HOOKS_ACTIVE >/dev/null; then
    echo "build/Murmeli.app contains the test hooks" >&2
    exit 1
  fi
  # Nor the test session's options of D-43 (#93, #95) or the stand-in browser; the test build has them, so the
  # search can see them.
  # The meeting's recording checks are in the test build only too (D-152): their usage lines tell.
  for tool in meeting-tap meeting-microphone; do
    if ! strings build/test/Murmeli.app/Contents/MacOS/Murmeli | grep -c "Usage: Murmeli $tool" >/dev/null; then
      echo "the test build has no $tool, so the check below would prove nothing" >&2
      exit 1
    fi
    if strings build/Murmeli.app/Contents/MacOS/Murmeli | grep -c "Usage: Murmeli $tool" >/dev/null; then
      echo "build/Murmeli.app contains $tool" >&2
      exit 1
    fi
  done
  for build in build/test/Murmeli.app build/Murmeli.app; do
    found=$(strings "$build/Contents/MacOS/Murmeli" \
      | grep -E -c -- '--test-(model-folder|model-mirror|rewriting-by-app|no-microphone)|io\.github\.nolvane\.murmeli\.(test\.web|updatetest)' || true)
    if [ "$build" = build/test/Murmeli.app ] && [ "$found" -lt 6 ]; then
      echo "the test build shows $found of the 6 test session strings, so the check below would prove nothing" >&2
      exit 1
    fi
    if [ "$build" = build/test/Murmeli.app ] && [ "$found" = 0 ]; then
      echo "the test build shows no test session option, so the check below would prove nothing" >&2
      exit 1
    fi
    if [ "$build" = build/Murmeli.app ] && [ "$found" != 0 ]; then
      echo "build/Murmeli.app contains a test session option" >&2
      exit 1
    fi
  done
  ./scripts/test-dictation.sh

  # The Dock's restore of a minimized window may make Murmeli the active app, so it is checked here, where the
  # keyboard may be taken, and not in the unseen UI checks (#260, D-132).
  step "Window restore from the Dock (stage and display)"
  build/tools/Murmeli.app/Contents/MacOS/Murmeli demo restore-check

  step "End-to-end first start from a local model mirror"
  ./scripts/test-first-start.sh

  step "End-to-end rewriting by app (app and website rules, voice note)"
  ./scripts/test-rewriting-apps.sh

  step "End-to-end model files deleted while running and after a restart"
  ./scripts/test-model-files.sh

  step "End-to-end dictionary in a chosen folder"
  ./scripts/test-dictionary-folder.sh

  step "End-to-end screen lock, wake and no microphone"
  ./scripts/test-lock-wake-mic.sh

  step "End-to-end read aloud (selection, stop, Esc, nothing selected, a dictation while reading)"
  ./scripts/test-read-aloud.sh

  step "End-to-end meeting: another app's sound through the process tap"
  ./scripts/test-meeting.sh

  step "End-to-end update through Sparkle from a local feed"
  ./scripts/test-update.sh
fi

printf '\nAll checks passed (%s)\n' "$stage"
