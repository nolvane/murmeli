#!/usr/bin/env bash
# Tests scripts/release-guards.sh, the two stops of make-release.sh (#288), with a throwaway repository as `origin` and a
# stand-in key tool, and that make-release.sh itself asks them before it builds anything or sends anything to Apple. Nothing
# here reads the keychain or talks to GitHub or Apple. Also that a build's command-line tools are noticed (D-154).
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
fail() { echo "FAIL: $1" >&2; failures=$((failures + 1)); }
expect() { # expect <label> <status> [text must contain]
  if [ "$status" != "$2" ]; then fail "$1: exit $status, expected $2 ($text)"; fi
  case "$text" in *"${3-}"*) ;; *) fail "$1: missing \"${3-}\" in: $text" ;; esac
}
run() { # run <function> <arguments>, with make-release.sh's shell options
  status=0
  text="$(set -euo pipefail; source "$root/scripts/release-guards.sh"; "$@" 2>&1)" || status=$?
}

# A clone and its origin, without the user's git settings (signing, hooks).
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com
git init --quiet --bare "$work/origin.git"
git init --quiet -b main "$work/clone"
cd "$work/clone"
git commit --quiet --allow-empty -m "First"
git remote add origin "$work/origin.git"
git tag v1.0.0
git push --quiet origin main v1.0.0
git tag v1.0.1

run check_version_is_new 1.2.0
expect "a new version goes on" 0
run check_version_is_new 1.0.1
expect "tagged only on this Mac" 1 "v1.0.1 is already tagged on this Mac"
expect "says what to do" 1 "Resources/Info.plist"
git tag -d v1.0.0 > /dev/null
run check_version_is_new 1.0.0
expect "tagged only on origin" 1 "v1.0.0 is already tagged on origin"
expect "names --test" 1 "--test"
run check_version_is_new 1.0
expect "a longer tag is not the same version" 0
git remote set-url origin "$work/gone.git"
run check_version_is_new 1.2.0
expect "origin can't be asked" 1 "Could not ask origin"

app="$work/Murmeli.app"
mkdir -p "$app/Contents"
/usr/libexec/PlistBuddy -c 'Add :SUPublicEDKey string public-key-of-the-app' "$app/Contents/Info.plist" > /dev/null
cat > "$work/generate_keys" <<'FAKE'
#!/bin/bash
# Only -p may be asked for: -x would write the private key to a file.
if [ "$*" != "-p" ]; then echo "asked for $*"; exit 9; fi
if [ -z "$FAKE_KEY" ]; then echo "ERROR! No existing signing key found!" >&2; exit 1; fi
echo "$FAKE_KEY"
FAKE
chmod +x "$work/generate_keys"
export FAKE_KEY=public-key-of-the-app
run check_update_key "$app" "$work/generate_keys"
expect "the right key goes on" 0
FAKE_KEY=another-public-key
run check_update_key "$app" "$work/generate_keys"
expect "another key" 1 "would refuse"
expect "another key points to the guide" 1 "docs/releasing.md"
FAKE_KEY=""
run check_update_key "$app" "$work/generate_keys"
expect "no key" 1 "No update signing key"
/usr/libexec/PlistBuddy -c 'Delete :SUPublicEDKey' "$app/Contents/Info.plist"
run check_update_key "$app" "$work/generate_keys"
expect "an app without a key" 1 "no SUPublicEDKey"

# make-release.sh itself, in a copy of its scripts with stand-ins for everything it builds, signs or sends: the order of
# what it did is in the log.
copy="$work/release"
mkdir -p "$copy/scripts" "$copy/Resources" "$copy/packaging/homebrew" "$copy/.build/artifacts/sparkle/Sparkle/bin" "$copy/bin"
cp "$root/scripts/make-release.sh" "$root/scripts/release-guards.sh" "$copy/scripts/"
cp "$root/packaging/homebrew/murmeli.rb" "$copy/packaging/homebrew/"
printf '.build\nbin\nbuild\ndist\n' > "$copy/.gitignore"
/usr/libexec/PlistBuddy -c 'Add :CFBundleShortVersionString string 1.0.0' "$copy/Resources/Info.plist" > /dev/null
cat > "$copy/scripts/build-app.sh" <<'FAKE'
#!/bin/bash
echo build >> "$LOG"
rm -rf build; mkdir -p build/Murmeli.app/Contents/MacOS; echo app > build/Murmeli.app/Contents/MacOS/Murmeli
/usr/libexec/PlistBuddy -c 'Add :SUPublicEDKey string public-key-of-the-app' build/Murmeli.app/Contents/Info.plist > /dev/null
FAKE
printf '#!/bin/bash\n' > "$copy/scripts/check-build-paths.sh"
printf 'resolve_identity() { identity_hash=none; identity_name=nobody; }\n' > "$copy/scripts/signing.sh"
printf 'notary_args=(--keychain-profile none)\ncheck_notary_credentials() { return 0; }\n' > "$copy/scripts/notary.sh"
cp "$work/generate_keys" "$copy/.build/artifacts/sparkle/Sparkle/bin/generate_keys"
printf '#!/bin/bash\necho appcast >> "$LOG"\n' > "$copy/.build/artifacts/sparkle/Sparkle/bin/generate_appcast"
printf '#!/bin/bash\necho "xcrun $1" >> "$LOG"\nif [ "$1 $2" = "notarytool submit" ]; then echo "{\\"status\\": \\"Accepted\\", \\"id\\": \\"1\\"}"; fi\n' > "$copy/bin/xcrun"
for tool in codesign spctl; do printf '#!/bin/bash\n' > "$copy/bin/$tool"; done
printf '#!/bin/bash\nif [ "$4" = --help ]; then exit 0; fi\nfor last; do :; done\necho image > "$last"\n' > "$copy/bin/diskutil"
chmod +x "$copy"/scripts/*.sh "$copy"/bin/* "$copy"/.build/artifacts/sparkle/Sparkle/bin/*
cd "$copy"
git init --quiet -b main
git add -A
git commit --quiet -m "Release scripts"
git remote add origin "$work/origin.git"
export LOG="$work/log"
release() { # release <arguments>
  : > "$LOG"
  rm -rf dist
  status=0
  text="$(PATH="$copy/bin:$PATH" bash scripts/make-release.sh "$@" 2>&1)" || status=$?
}

FAKE_KEY=public-key-of-the-app
release 1.0.0
expect "make-release of a published version" 1 "v1.0.0 is already tagged on origin"
if [ -s "$LOG" ] || [ -e dist ]; then fail "make-release of a published version still did: $(cat "$LOG")"; fi
release --test 1.0.0
expect "--test of a published version" 0 "not for publishing"
if ! [ -e dist/test/Murmeli-1.0.0.dmg ]; then fail "--test wrote no disk image"; fi
release 1.3.0
expect "a version that differs from Info.plist" 2 "says 1.0.0"

/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.3.0' Resources/Info.plist
git commit --quiet -am "1.3.0"
FAKE_KEY=another-public-key
release 1.3.0
expect "make-release with another key" 1 "would refuse"
if [ "$(cat "$LOG")" != build ] || [ -e dist/updates/appcast.xml ]; then fail "make-release with another key did: $(tr '\n' ' ' < "$LOG")"; fi
FAKE_KEY=public-key-of-the-app
release 1.3.0
expect "make-release of a new version" 0 "Release 1.3.0 is ready"
if ! grep -q "^appcast$" "$LOG"; then fail "make-release of a new version wrote no appcast"; fi

# The command-line tools are only in the tools build (D-154): what build-app.sh asks of every binary, with text files as binaries.
cd "$root"
marker() { status=0; text="$(scripts/check-tools-marker.sh "$@" 2>&1)" || status=$?; }
echo "This Murmeli has no commands." > "$work/shipping"
{ cat "$work/shipping"; for tool in transcribe translate rewrite sounds demo; do echo "Usage: Murmeli $tool <file>"; done; } > "$work/tools"
echo "something else" > "$work/other"
marker "$work/shipping" 0
expect "an app without tools" 0
marker "$work/tools" 0
expect "an app with tools" 1 "only the tools build may have"
marker "$work/tools" 1
expect "the tools build" 0
marker "$work/shipping" 1
expect "a tools build without tools" 1 "prove nothing"
marker "$work/other" 0
expect "no Murmeli" 1 "nothing can be said"
marker "$work/gone" 0
if [ "$status" = 0 ]; then fail "a missing binary passed"; fi
status=0
text="$(TOOLS=1 RELEASE=1 bash scripts/build-app.sh 2>&1)" || status=$?
expect "a release with tools" 1 "a build of its own"

if [ "$failures" -gt 0 ]; then
  echo "$failures release guard test(s) failed." >&2
  exit 1
fi
echo "Release guard tests passed."
