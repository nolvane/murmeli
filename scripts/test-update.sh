#!/usr/bin/env bash
# Update through Sparkle from a local feed (#97, D-16, D-39, D-43). "Murmeli Update Test" 0.0.1 and 0.0.2 are built
# as the app that ships (Sparkle, signing order, entitlements, Info.plist) but with their own bundle identifier,
# a key pair made for this run and a feed on 127.0.0.1:
#   1. a feed signed with another key: Sparkle refuses it, the archive is never downloaded, the app stays 0.0.1;
#   2. the feed signed with the run's key: 0.0.2 is found, installed through Sparkle's window and relaunched by
#      itself, at the same place, with a valid signature.
# Never the release key, the keychain or the internet. Sparkle's window is pressed from inside the app, so no key
# is sent. Release stage; needs the Sparkle tools (.build/artifacts) and a signing identity.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="update"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

UPDATE_ID="io.github.nolvane.murmeli.updatetest"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
step="preconditions"
[ -x "$SPARKLE_BIN/sign_update" ] || fail "missing $SPARKLE_BIN/sign_update: run swift build once"
installed="$session/Applications/Murmeli.app"
update_pids=""

# Everything the update test leaves outside the session folder goes, also after a failure.
check_cleanup() {
  local pid
  for pid in $update_pids $(pgrep -f "$session/Applications/Murmeli.app/Contents/MacOS/Murmeli" || true); do
    kill "$pid" 2>/dev/null || true
  done
  pkill -f "$UPDATE_ID" 2>/dev/null || true
  pkill -f "$session/.*/Autoupdate" 2>/dev/null || true
  [ -n "${feed_pid:-}" ] && kill "$feed_pid" 2>/dev/null || true
  # A dying app or Sparkle can still write its defaults; wait until they are gone, at most 5 s.
  for _ in $(seq 1 50); do
    pgrep -f "$UPDATE_ID|$session/Applications/Murmeli.app|$session/.*/Autoupdate" >/dev/null || break
    sleep 0.1
  done
  defaults delete "$UPDATE_ID" >/dev/null 2>&1 || true
  # cfprefsd keeps an empty file behind after the delete.
  rm -f "$HOME/Library/Preferences/$UPDATE_ID.plist"
  rm -rf "$HOME/Library/Caches/$UPDATE_ID" "$HOME/Library/HTTPStorages/$UPDATE_ID" \
    "$HOME/Library/HTTPStorages/$UPDATE_ID.binarycookies" "$HOME/Library/Saved Application State/$UPDATE_ID.savedState"
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  for app in "$installed" "$session/v1/Murmeli.app" "$session/v2/Murmeli.app"; do
    [ -d "$app" ] && "$lsregister" -u "$app" 2>/dev/null || true
  done
}

step="keys"
swiftc -O scripts/update-keys.swift -o "$session/update-keys" || fail "the key maker does not compile"
mkdir -p "$session/keys"
"$session/update-keys" "$session/keys/a.priv" "$session/keys/a.pub"
"$session/update-keys" "$session/keys/b.priv" "$session/keys/b.pub"
if [ -s packaging/sparkle-public-key.txt ]; then
  [ "$(cat "$session/keys/a.pub")" != "$(tr -d '[:space:]' < packaging/sparkle-public-key.txt)" ] \
    || fail "the run's key equals the release key"
fi

step="feed"
feed="$session/feed"
mkdir -p "$feed"
python3 -I scripts/update-feed-server.py "$feed" "$session/feed.port" "$session/feed.log" &
feed_pid=$!
for _ in $(seq 1 50); do [ -s "$session/feed.port" ] && break; sleep 0.1; done
[ -s "$session/feed.port" ] || fail "the local feed did not start"
base="http://127.0.0.1:$(cat "$session/feed.port")"

step="build"
for version in 1 2; do
  UPDATE_TEST=1 OUTPUT_DIR="$session/v$version" VERSION="0.0.$version" BUILD_NUMBER="$version" \
    UPDATE_FEED_URL="$base/appcast.xml" UPDATE_PUBLIC_KEY="$session/keys/a.pub" \
    scripts/build-app.sh >"$session/build-$version.log" 2>&1 || { tail -5 "$session/build-$version.log" >&2; fail "the update test build 0.0.$version failed"; }
  info="$session/v$version/Murmeli.app/Contents/Info.plist"
  [ "$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$info")" = "$base/appcast.xml" ] || fail "0.0.$version has another feed"
  [ "$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$info")" = "$(cat "$session/keys/a.pub")" ] || fail "0.0.$version has another key"
  /usr/libexec/PlistBuddy -c "Print :SUAutomaticallyUpdate" "$info" >/dev/null 2>&1 && fail "0.0.$version installs updates by itself"
done
ditto -c -k --keepParent "$session/v2/Murmeli.app" "$feed/Murmeli-0.0.2.zip"
enclosure="$("$SPARKLE_BIN/sign_update" --ed-key-file "$session/keys/a.priv" "$feed/Murmeli-0.0.2.zip")"
appcast() {
  cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Murmeli Update Test</title>
    <item>
      <title>0.0.2</title>
      <sparkle:version>2</sparkle:version>
      <sparkle:shortVersionString>0.0.2</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="$base/Murmeli-0.0.2.zip" $enclosure type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
}
for key in a b; do
  appcast >"$session/appcast-$key.xml"
  "$SPARKLE_BIN/sign_update" --ed-key-file "$session/keys/$key.priv" --disable-signing-warning "$session/appcast-$key.xml" >/dev/null
done
echo "ok   built 0.0.1 and 0.0.2 with the run's key and a feed on 127.0.0.1"

step="install 0.0.1"
mkdir -p "$session/Applications"
ditto "$session/v1/Murmeli.app" "$installed"
defaults write "$UPDATE_ID" MurmeliTestSession "$session"
defaults write "$UPDATE_ID" AppleLanguages -array en
defaults write "$UPDATE_ID" SUEnableAutomaticChecks -bool false
defaults write "$UPDATE_ID" SUHasLaunchedBefore -bool true
: >"$session/steps.log"
open -n "$installed"
wait_step "version 0.0.1 1" 30 || fail "0.0.1 did not start within 30 s"
update_pids="$(pgrep -f "$installed/Contents/MacOS/Murmeli" | head -1 || true)"
echo "ok   0.0.1 started"

press() {
  local count
  for _ in $(seq 1 20); do
    count="$(steps "update press $1 pressed")"
    lines="$(steps "update press $1")"
    send_command update-press "$1"
    wait_step "update press $1" 3 "$lines" || true
    [ "$(steps "update press $1 pressed")" -gt "$count" ] && return 0
    sleep 0.5
  done
  fail "no button to $1 in Sparkle's window: $(grep "^update press $1" "$session/steps.log" | tail -1)"
}

step="feed signed with another key"
cp "$session/appcast-b.xml" "$feed/appcast.xml"
answers="$(steps "update refused\|update found\|update none")"
send_command update-check
# On a check the user started, Sparkle shows its error window first and may report the abort only once that
# window is dismissed; so dismiss whatever error window is up until Sparkle answers.
deadline=$((SECONDS + 30))
until [ "$(steps "update refused\|update found\|update none")" -gt "$answers" ]; do
  [ "$SECONDS" -lt "$deadline" ] || fail "Sparkle did not answer within 30 s"
  sleep 1
  grep -q "^update found" "$session/steps.log" || send_command update-press dismiss
done
grep -q "^update found" "$session/steps.log" && fail "Sparkle accepted a feed signed with another key"
grep -q "^update refused" "$session/steps.log" || fail "$(grep "^update " "$session/steps.log" | tail -1)"
echo "     $(grep "^update refused" "$session/steps.log" | tail -1)"
# The error window, if Sparkle reported before it was dismissed.
send_command update-press dismiss
grep -q "Murmeli-0.0.2.zip" "$session/feed.log" && fail "the archive was downloaded although the feed was refused"
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$installed/Contents/Info.plist")" = 0.0.1 ] \
  || fail "the app changed although the feed was refused"
echo "ok   feed signed with another key: refused, nothing downloaded, still 0.0.1"

step="feed signed with the run's key"
cp "$session/appcast-a.xml" "$feed/appcast.xml"
send_command update-check
wait_step "update found 0.0.2" 30 || fail "Sparkle did not find 0.0.2 within 30 s: $(grep "^update " "$session/steps.log" | tail -1)"
press install
wait_step "update downloaded" 60 || fail "the update was not downloaded within 60 s: $(grep "^update " "$session/steps.log" | tail -1)"
old_pid="$update_pids"
# Sparkle may install and relaunch straight after "Install Update", or first show "Install and Relaunch"; press
# that button only while nothing is installing yet.
deadline=$((SECONDS + 60))
until [ "$(steps "version 0.0.2 2")" -gt 0 ]; do
  [ "$SECONDS" -lt "$deadline" ] || fail "0.0.2 did not start within 60 s: $(grep "^update " "$session/steps.log" | tail -1)"
  sleep 1
  # Written without waiting for an answer: the old app may quit before it reads it.
  grep -q "^update installing" "$session/steps.log" || echo "update-press relaunch" >>"$session/commands"
done
new_pid="$(pgrep -f "$installed/Contents/MacOS/Murmeli" | head -1 || true)"
update_pids="$new_pid"
[ -n "$new_pid" ] && [ "$new_pid" != "$old_pid" ] || fail "0.0.2 is not a new process"
kill -0 "$old_pid" 2>/dev/null && fail "0.0.1 is still running"
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$installed/Contents/Info.plist")" = 0.0.2 ] \
  || fail "the app at the same place does not read 0.0.2"
codesign --verify --deep --strict "$installed" || fail "the updated app's signature does not check out"
[ "$(grep -c "Murmeli-0.0.2.zip" "$session/feed.log")" = 1 ] || fail "the archive was requested $(grep -c "Murmeli-0.0.2.zip" "$session/feed.log") times"
echo "ok   feed signed with the run's key: 0.0.2 installed and relaunched at the same place"

step="quit"
send_command quit
for _ in $(seq 1 50); do kill -0 "$new_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$new_pid" 2>/dev/null && fail "quit did not end 0.0.2"
update_pids=""
grep -v '^200 \|^304 ' "$session/feed.log" | grep -q . && fail "the feed answered with an error: $(grep -v '^200 \|^304 ' "$session/feed.log" | head -3 | tr '\n' ' ')"

step="owner's data"
[ "$(owner_state)" = "$owner_before" ] || fail "the owner's settings, history or model files changed during the test"
echo "All update checks passed"
