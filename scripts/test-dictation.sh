#!/usr/bin/env bash
# End-to-end test of the dictation flow (#45, D-28): starts the test build (TEST_HOOKS=1
# scripts/build-app.sh), dictates a spoken English clip through the push-to-talk and the hands-free
# shortcut, and checks that the words land in a text field of another app and the clipboard comes back. A click on the
# pill ends a hands-free dictation, a push-to-talk hold and a voice note, and VoiceOver's press ends one too (#230).
# No microphone, no key pressed by a person; throwaway settings, history and dictionary. The owner's
# settings and history are checked to be unchanged afterwards, and the clipboard is put back. The harness
# (failure line, keys, owner state, cleanup) is shared with the other checks in scripts/test-session.sh (D-43).
#
# One-time setup (docs/releasing.md): Accessibility for "Murmeli Test" (build/test/Murmeli.app) and for
# "Murmeli Test Keys" (build/test/Murmeli Test Keys.app), which sends the keys. Needs an unlocked screen for
# about a minute.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="dictation test"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

# The clip: Daniel (English, UK), picked by name and locale.
# shellcheck source=scripts/voices.sh
source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
expected=(quarterly report team friday)

# The test build runs in English whatever the Mac's language: the key helper finds the pill by its English name
# "Stop dictation" (#255). On this first start the session's spoken languages follow, English only, like the clip.
start_test_build -AppleLanguages "(en)"
wait_model 240
start_target

# Longest time a step may hold the main thread (three frames at 60 Hz).
main_thread_limit_ms=50

# Runs one dictation with $1 and checks the text field, the clipboard and the main thread: hold (push-to-talk), toggle
# (hands-free), click (hands-free, ended by a click on the pill, #230), hold-click (a hold ended by a click on the pill;
# letting go afterwards starts and ends nothing) or press (hands-free, ended by VoiceOver's press on the pill).
dictate() {
  local how=$1 recordings transcriptions pastes bookkeepings stops
  local speak
  # Let go 0.2 s before the clip ends, while "Friday" is still being spoken: the microphone's tail after the
  # release must catch the end of the last word (#74, D-37). The clip ends with that word.
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  recordings="$(steps "recording started")"
  transcriptions="$(steps "transcribed")"
  pastes="$(steps "pasted\|copied only")"
  bookkeepings="$(steps "main thread bookkeeping")"
  stops="$(steps "stopped by the pill")"
  "$helper" clipboard-mark "murmeli-test-marker"
  step="$how: text field in front"
  "$helper" frontmost "$TARGET_ID" || fail "see above"
  step="$how: shortcut"
  case "$how" in
    hold) keys hold "$speak" & hold_pid=$! ;;
    # Held on for 3 s after the click: the release must start and end nothing (AC4).
    hold-click) keys hold "$(echo "$speak + 3" | bc)" & hold_pid=$! ;;
    *) keys toggle || fail "the key helper failed" ;;
  esac
  wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
  case "$how" in
    hold)
      wait "$hold_pid" || fail "the key helper failed"
      hold_pid="" ;;
    toggle)
      sleep "$speak"
      keys toggle || fail "the key helper failed" ;;
    click | hold-click | press)
      sleep "$speak"
      step="$how: the pill"
      keys "pill-$([ "$how" = press ] && echo press || echo click)" "$app_pid" || fail "see above"
      wait_step "stopped by the pill" 3 "$stops" || fail "the pill did not stop the recording within 3 s" ;;
  esac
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
      "$helper" frontmost "$TARGET_ID" 2>&1 | sed 's/^/In front: /' >&2 || true
      fail "missing$missing in the text field: $(cat "$session/field.txt" 2>/dev/null)"
    fi
    sleep 0.2
  done
  step="$how: clipboard"
  "$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
  # A click on the pill takes neither the focus nor the click from the app in front (#230, AC1, AC2).
  step="$how: text field still in front"
  "$helper" frontmost "$TARGET_ID" || fail "see above"
  if [ "$how" = hold-click ]; then
    step="$how: release after the click"
    wait "$hold_pid" || fail "the key helper failed"
    hold_pid=""
    sleep 1
    [ "$(steps "recording started")" = "$((recordings + 1))" ] || fail "letting go after the click started another recording"
    [ "$(steps "stopped by the pill")" = "$((stops + 1))" ] || fail "the pill stopped more than once"
  fi
  # The overlay keeps moving: no step of the app holds the main thread for longer than three 60 Hz frames
  # (#56, D-31). Milliseconds only.
  step="$how: main thread"
  wait_step "main thread bookkeeping" 3 "$bookkeepings" || fail "no main thread timings within 3 s"
  local busy
  busy="$(grep "^main thread" "$session/steps.log" | tail -5)"
  echo "$busy" | sed "s/^/     $how: /"
  echo "$busy" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
    && fail "the main thread was busy for longer than $main_thread_limit_ms ms, the overlay would stop"
  echo "ok   $how: $(cat "$session/field.txt")"
  # Words from corrections (#77, D-41): "quarterly" corrected by hand to "Kwarterly", then the field is left;
  # the watch reads the field once more and counts or ignores the correction.
  # Counted for the first two dictations; then "Kwarterly" is in the dictionary and the same correction is ignored
  # (#255).
  step="$how: correction"
  local expected_outcome=counted other_outcome=ignored before_both before_other
  case "$how" in hold | toggle) ;; *) expected_outcome=ignored other_outcome=counted ;; esac
  before_both="$(steps "correction counted\|correction ignored")"
  before_other="$(steps "correction $other_outcome")"
  echo "quarterly Kwarterly" >"$session/field.txt.correct"
  wait_step "correction counted\|correction ignored" 5 "$before_both" \
    || fail "the hand correction was neither counted nor ignored within 5 s: $(cat "$session/field.txt" 2>/dev/null)"
  [ "$(steps "correction $other_outcome")" = "$before_other" ] \
    || fail "the hand correction was $other_outcome instead of $expected_outcome"
  rm -f "$session/field.txt"
  sleep 0.6
}

dictate hold
dictate toggle

# A shortcut with push to talk's own key (#305, D-161): the hold it started is dropped without a word, the last dictation is
# pasted again, and nothing is transcribed.
step="shortcut with the push-to-talk key"
"$helper" frontmost "$TARGET_ID" || fail "see above"
cancelled="$(steps "cancelled")"
again="$(steps "paste last")"
pastes="$(steps "pasted\|copied only")"
transcriptions="$(steps "transcribed")"
keys talk-paste-last || fail "the key helper failed"
wait_step "paste last" 3 "$again" || fail "the shortcut did not paste the last dictation within 3 s"
wait_step "pasted\|copied only" 5 "$pastes" || fail "nothing was pasted within 5 s"
sleep 1
[ "$(steps "cancelled")" = "$((cancelled + 1))" ] || fail "the push-to-talk hold was not dropped"
[ "$(steps "transcribed")" = "$transcriptions" ] || fail "the shortcut was dictated too"
rm -f "$session/field.txt"
echo "ok   shortcut with the push-to-talk key: pasted again, nothing dictated"

# The same correction twice: the word is in the session's dictionary now, before the dictations that expect it to be
# ignored (#255).
step="word from corrections"
deadline=$((SECONDS + 3))
until grep -qx "Kwarterly" "$session/Dictionary.txt" 2>/dev/null; do
  [ "$SECONDS" -lt "$deadline" ] || fail "\"Kwarterly\" is not in the dictionary after two corrections"
  sleep 0.2
done
echo "ok   word from corrections: Kwarterly added"
# Writing the word (main thread "corrections") stays within the limit too (D-31).
wait_step "main thread corrections" 3 || fail "no main thread timing for writing the word from corrections"
grep "^main thread corrections" "$session/steps.log" | sed "s/^/     /"

dictate click
dictate hold-click
dictate press

# No main-thread step of the dictations stays over the limit (D-31).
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
  "$helper" frontmost "$TARGET_ID" || fail "see above"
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

# A click on the pill ends a voice note as its shortcut does: the note is saved (#230, AC3).
step="note: click"
saved="$(steps "note saved")"
record_note
keys pill-click "$app_pid" || fail "see above"
wait_step "note saved" 20 "$saved" || fail "a click on the pill did not save the note within 20 s"
[ "$(note_files)" = 2 ] || fail "expected two note files, found $(note_files)"
"$helper" frontmost "$TARGET_ID" || fail "see above"
echo "ok   note: ended by a click on the pill"

# Every main-thread step of the run, notes included, stays within the limit (D-31).
step="main thread"
grep "^main thread" "$session/steps.log" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
  && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(grep "^main thread" "$session/steps.log" | sort -k4 -n | tail -1)"

check_owner_data
echo "All dictation checks passed"
