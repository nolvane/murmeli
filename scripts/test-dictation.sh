#!/usr/bin/env bash
# End-to-end test of the dictation flow (#45, D-28): starts the test build (TEST_HOOKS=1
# scripts/build-app.sh), dictates a spoken English clip through the push-to-talk and the hands-free
# shortcut, and checks that the words land in a text field of another app and the clipboard comes back.
# No microphone, no key pressed by a person; throwaway settings, history and dictionary. The owner's
# settings and history are checked to be unchanged afterwards, and the clipboard is put back.
#
# One-time setup (docs/releasing.md): Accessibility for "Murmeli Test" (build/test/Murmeli.app) and for
# "Murmeli Test Keys" (build/test/Murmeli Test Keys.app), which sends the keys. Needs an unlocked screen for
# about a minute.
set -euo pipefail

cd "$(dirname "$0")/.."
TEST_APP="build/test/Murmeli.app"
KEYS_APP="build/test/Murmeli Test Keys.app"
MODEL="$HOME/Library/Application Support/Murmeli/Models/parakeet-ultra"
OWNER_DOMAIN="io.github.nolvane.murmeli"
OWNER_HISTORY="$HOME/Library/Application Support/Murmeli/History"

step="preconditions"
fail() {
  echo "FAIL dictation test, step \"$step\": $1" >&2
  if [ -s "${session:-}/steps.log" ]; then
    echo "Steps of Murmeli Test:" >&2
    sed 's/^/  /' "$session/steps.log" >&2
  fi
  exit 1
}

for app in "$TEST_APP" "$KEYS_APP"; do
  [ -d "$app" ] || fail "missing $app: run TEST_HOOKS=1 scripts/build-app.sh first"
  if codesign -dv "$app" 2>&1 | grep -c "Signature=adhoc" >/dev/null; then
    fail "$app is signed ad hoc, so macOS forgets its Accessibility access: rebuild it with a signing identity"
  fi
done
[ -d "$MODEL" ] || fail "the speech model is not on this Mac: start Murmeli once and let it download the model"

session="$(mktemp -d)"
saved_clipboard=0
app_pid=""
target_pid=""
hold_pid=""
# Passed or failed: the test processes quit, the owner's clipboard comes back, the session folder goes.
cleanup() {
  # An interrupted hold must not leave Control down.
  if [ -n "$hold_pid" ]; then kill "$hold_pid" 2>/dev/null || true; keys hold 0 2>/dev/null || true; fi
  [ -n "$target_pid" ] && kill "$target_pid" 2>/dev/null || true
  [ -n "$app_pid" ] && kill "$app_pid" 2>/dev/null || true
  pkill -f "$TEST_APP/Contents/MacOS/Murmeli --test-session $session" 2>/dev/null || true
  [ "$saved_clipboard" = 1 ] && "$helper" clipboard-restore "$session/clipboard" 2>/dev/null || true
  # A folder left read-only by the notes check must not keep dictated text behind.
  chmod -R u+w "$session" 2>/dev/null || true
  rm -rf "$session"
}
trap cleanup EXIT
helper="$session/helper"
# Runs a key command in the signed key app, so macOS asks that app for the grant to post keys. It succeeds
# when the app printed "ok"; otherwise its message goes to stderr.
keys() {
  local out timeout=10
  [ "$1" = hold ] && timeout="$(echo "${2:-0} + 10" | bc | cut -d. -f1)"
  out="$(mktemp "$session/keys.XXXXXX")"
  open -n -g "$KEYS_APP" --stdout "$out.out" --stderr "$out.err" --args "$@" || return 1
  local deadline=$((SECONDS + timeout))
  while [ "$SECONDS" -lt "$deadline" ]; do
    grep -qx "ok" "$out.out" 2>/dev/null && return 0
    if [ -s "$out.err" ]; then cat "$out.err" >&2; return 1; fi
    sleep 0.1
  done
  echo "Murmeli Test Keys did not answer within $timeout s." >&2
  return 1
}
# The text field runs as a small app launched through LaunchServices, so macOS lets it come to the front.
target_app="$session/Dictation Target.app"
target="$target_app/Contents/MacOS/dictation-target"
mkdir -p "$target_app/Contents/MacOS"
cat >"$target_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>dictation-target</string>
  <key>CFBundleIdentifier</key><string>io.github.nolvane.murmeli.test.target</string>
  <key>CFBundleName</key><string>Dictation Target</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc -O scripts/test-dictation-helper.swift -o "$helper" || fail "the key helper does not compile"
keys preflight || fail "see above"
"$helper" shortcuts || fail "see above"
swiftc -O scripts/dictation-target.swift -o "$target" || fail "the text field window does not compile"

# The owner's data before: the settings that matter (read only), and the history's checksum.
owner_state() {
  local key
  for key in shortcut.pushToTalk shortcut.toggle spokenLanguages historyRetention dictionaryFolder stats languageUsage; do
    printf '%s ' "$key"
    defaults read "$OWNER_DOMAIN" "$key" 2>/dev/null | shasum -a 256 || true
  done
  if [ -d "$OWNER_HISTORY" ]; then find "$OWNER_HISTORY" -type f -exec shasum -a 256 {} + | sort; fi
  local folder
  folder="$(defaults read "$OWNER_DOMAIN" dictionaryFolder 2>/dev/null || echo "$HOME/Library/Application Support/Murmeli")"
  if [ -f "$folder/Dictionary.txt" ]; then shasum -a 256 "$folder/Dictionary.txt"; fi
}
before="$(owner_state)"

"$helper" clipboard-save "$session/clipboard"
saved_clipboard=1

# The clip: Daniel (English, UK), picked by name and locale.
# shellcheck source=scripts/voices.sh
source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
expected=(quarterly report team friday)

# Number of steps.log lines starting with $1.
steps() {
  local count
  count="$(grep -c "^$1" "$session/steps.log" 2>/dev/null)" || true
  echo "${count:-0}"
}

# Waits until steps.log has more than $3 (default 0) lines starting with $1, at most $2 seconds.
wait_step() {
  local deadline=$((SECONDS + $2))
  while [ "$SECONDS" -lt "$deadline" ]; do
    [ "$(steps "$1")" -gt "${3:-0}" ] && return 0
    sleep 0.2
  done
  return 1
}

step="app start"
open -n "$TEST_APP" --args --test-session "$session"
wait_step "started" 20 || fail "the test build did not start within 20 s"
app_pid="$(pgrep -f "$TEST_APP/Contents/MacOS/Murmeli --test-session $session" | head -1 || true)"
if grep -q "^accessibility missing" "$session/steps.log"; then
  fail "Murmeli Test has no Accessibility access: allow it once in System Settings → Privacy & Security → Accessibility"
fi
grep -q "^shortcut unavailable" "$session/steps.log" && fail "another app owns the test shortcut Control-Option-Shift-F19"

step="model ready"
wait_step "model" 240 || fail "the speech model was not ready within 240 s (the first start of a new test build prepares it for the Neural Engine)"
grep -q "^model failed" "$session/steps.log" && fail "the speech model could not be loaded"

step="text field"
open -n "$target_app" --args "$session/field.txt" 120
for _ in $(seq 1 25); do [ -f "$session/field.txt" ] && break; sleep 0.2; done
[ -f "$session/field.txt" ] || fail "the text field window did not start"
target_pid="$(pgrep -f "$target" | head -1 || true)"
sleep 1

# Longest time a step may hold the main thread (three frames at 60 Hz).
main_thread_limit_ms=50

# Runs one dictation with $1 (hold or toggle) and checks the text field, the clipboard and the main thread.
dictate() {
  local how=$1 recordings transcriptions pastes bookkeepings
  local speak
  # Let go 0.2 s before the clip ends, while "Friday" is still being spoken: the microphone's tail after the
  # release must catch the end of the last word (#74, D-37). The clip ends with that word.
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  recordings="$(steps "recording started")"
  transcriptions="$(steps "transcribed")"
  pastes="$(steps "pasted\|copied only")"
  bookkeepings="$(steps "main thread bookkeeping")"
  "$helper" clipboard-mark "murmeli-test-marker"
  step="$how: text field in front"
  "$helper" frontmost io.github.nolvane.murmeli.test.target || fail "see above"
  step="$how: shortcut"
  if [ "$how" = hold ]; then
    keys hold "$speak" &
    hold_pid=$!
  else
    keys toggle || fail "the key helper failed"
  fi
  wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
  if [ "$how" = hold ]; then
    wait "$hold_pid" || fail "the key helper failed"
    hold_pid=""
  else
    sleep "$speak"
    keys toggle || fail "the key helper failed"
  fi
  step="$how: transcription"
  wait_step "transcribed" 15 "$transcriptions" || fail "no transcription within 15 s after the release"
  step="$how: paste"
  wait_step "pasted\|copied only" 5 "$pastes" || fail "nothing was pasted within 5 s"
  case "$(grep "^pasted\|^copied only" "$session/steps.log" | tail -1)" in
    "copied only"*) fail "the text was only copied: Murmeli Test has no Accessibility access" ;;
    "pasted without a text field") fail "the paste found no text field" ;;
  esac
  step="$how: text in the field"
  local text missing deadline=$((SECONDS + 3))
  while :; do
    text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt" 2>/dev/null || true)"
    missing=""
    for word in "${expected[@]}"; do
      [[ " $text " =~ [^a-z]$word[^a-z] ]] || missing="$missing $word"
    done
    [ -z "$missing" ] && break
    if [ "$SECONDS" -ge "$deadline" ]; then
      "$helper" frontmost io.github.nolvane.murmeli.test.target 2>&1 | sed 's/^/In front: /' >&2 || true
      fail "missing$missing in the text field: $(cat "$session/field.txt" 2>/dev/null)"
    fi
    sleep 0.2
  done
  step="$how: clipboard"
  "$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
  # The overlay keeps moving: no step of the app holds the main thread for longer than three 60 Hz frames
  # (#56, D-31). Milliseconds only.
  step="$how: main thread"
  wait_step "main thread bookkeeping" 3 "$bookkeepings" || fail "no main thread timings within 3 s"
  local busy
  busy="$(grep "^main thread" "$session/steps.log" | tail -4)"
  echo "$busy" | sed "s/^/     $how: /"
  echo "$busy" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
    && fail "the main thread was busy for longer than $main_thread_limit_ms ms, the overlay would stop"
  echo "ok   $how: $(cat "$session/field.txt")"
  # Words from corrections (#77, D-41): "quarterly" corrected by hand to "Kwarterly", then the field is left;
  # the watch reads the field once more and counts the correction.
  step="$how: correction"
  local corrections
  corrections="$(steps "correction counted")"
  echo "quarterly Kwarterly" >"$session/field.txt.correct"
  wait_step "correction counted" 5 "$corrections" || fail "the hand correction was not counted within 5 s: $(cat "$session/field.txt" 2>/dev/null)"
  rm -f "$session/field.txt"
  sleep 0.6
}

dictate hold
dictate toggle

# The same correction twice: the word is in the session's dictionary now.
step="word from corrections"
grep -qx "Kwarterly" "$session/Dictionary.txt" || fail "\"Kwarterly\" is not in the dictionary after two corrections"
echo "ok   word from corrections: Kwarterly added"
# Writing the word (main thread "corrections") stays within the limit too (D-31).
grep "^main thread corrections" "$session/steps.log" | sed "s/^/     /" \
  || fail "no main thread timing for writing the word from corrections"
grep "^main thread" "$session/steps.log" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
  && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(grep "^main thread" "$session/steps.log" | sort -k4 -n | tail -1)"

# Voice notes (#85, D-42): the note shortcut twice around the clip saves one Markdown file in the session's
# notes folder; nothing is pasted and the clipboard keeps its marker. Esc drops a note; a folder that can't be
# written keeps no file, and the text goes to the clipboard.
notes_dir="$session/Notes"
note_files() { find "$notes_dir" -name '*.md' 2>/dev/null | wc -l | tr -d ' '; }
record_note() {
  local recordings speak
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  recordings="$(steps "recording started")"
  "$helper" frontmost io.github.nolvane.murmeli.test.target || fail "see above"
  keys note || fail "the key helper failed"
  wait_step "recording started" 5 "$recordings" || fail "the note shortcut did not start a recording within 5 s"
  sleep "$speak"
}

step="note: saved"
"$helper" clipboard-mark "murmeli-test-marker"
saved="$(steps "note saved")"
record_note
keys note || fail "the key helper failed"
wait_step "note saved" 20 "$saved" || fail "no note was saved within 20 s"
[ "$(note_files)" = 1 ] || fail "expected one note file, found $(note_files)"
note_file="$(find "$notes_dir" -name '*.md' | head -1)"
note_text="$(tr '[:upper:]' '[:lower:]' <"$note_file")"
for word in "${expected[@]}"; do
  [[ " $note_text " =~ [^a-z]$word[^a-z] ]] || fail "missing $word in the note: $(cat "$note_file")"
done
[[ "$(basename "$note_file")" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}\.[0-9]{2}\ .+\.md$ ]] \
  || fail "the note's name does not start with the date and time: $(basename "$note_file")"
[ -s "$session/field.txt" ] && fail "the note was pasted into the text field: $(cat "$session/field.txt")"
"$helper" clipboard-wait "murmeli-test-marker" 1 || fail "the note changed the clipboard"
echo "ok   note: $(basename "$note_file")"

step="note: Esc"
cancelled="$(steps "cancelled")"
record_note
keys escape || fail "the key helper failed"
wait_step "cancelled" 3 "$cancelled" || fail "Esc did not cancel the note within 3 s"
sleep 1
[ "$(note_files)" = 1 ] || fail "Esc during a note still saved a file"
echo "ok   note: Esc saves nothing"

step="note: folder not writable"
chmod a-w "$notes_dir"
failed="$(steps "note not saved")"
record_note
keys note || fail "the key helper failed"
wait_step "note not saved" 20 "$failed" || { chmod u+w "$notes_dir"; fail "a note into a read-only folder did not say it was not saved"; }
chmod u+w "$notes_dir"
[ "$(note_files)" = 1 ] || fail "a file appeared in the read-only folder"
"$helper" clipboard-has quarterly || fail "the note that could not be saved is not on the clipboard"
echo "ok   note: read-only folder, text kept on the clipboard"

# Every main-thread step of the run, notes included, stays within the limit (D-31).
step="main thread"
grep "^main thread" "$session/steps.log" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
  && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(grep "^main thread" "$session/steps.log" | sort -k4 -n | tail -1)"

step="owner's data"
[ "$(owner_state)" = "$before" ] || fail "the owner's settings or history changed during the test"
echo "All dictation checks passed"
