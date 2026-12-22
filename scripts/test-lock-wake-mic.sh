#!/usr/bin/env bash
# Screen lock, wake and no microphone (#98, #11, D-26, D-43). The `lock` and `wake` commands post the workspace
# notifications inside the test build only (never the system-wide ones other apps react to).
#   1. a lock during a push-to-talk hold cancels it: nothing transcribed or pasted, field and clipboard unchanged;
#   2. a lock that swallowed the release, then a wake: the next hold records and pastes, no second press needed;
#   3. the input changes in the middle of a hold (the `input` command, #283): the recording goes on and every word is
#      pasted; with no input left, what was said before is pasted;
#   4. started with `--test-no-microphone`, the real microphone check (D-26) finds no device: two holds each say
#      "No microphone found." with the pill on screen, and nothing records or pastes. macOS is never asked for
#      microphone access.
# Release stage; needs what scripts/test-dictation.sh needs.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="lock, wake and no microphone"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
expected=(quarterly report team friday)

start_test_build
wait_model 240
start_target

step="lock during a hold"
"$helper" clipboard-mark "murmeli-test-marker"
"$helper" frontmost "$TARGET_ID" || fail "see above"
recordings="$(steps "recording started")"
transcriptions="$(steps "transcribed")"
pastes="$(steps "pasted\|copied only")"
locks="$(steps "cancelled: screen locked")"
stops="$(steps "audio source stopped")"
keys hold 4 &
hold_pid=$!
wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
sleep 1
send_command lock
wait_step "cancelled: screen locked" 3 "$locks" || fail "the lock did not cancel the dictation"
wait_step "audio source stopped" 3 "$stops" || fail "the audio source was not stopped by the lock"
wait "$hold_pid" || fail "the key helper failed"
hold_pid=""
sleep 5
[ "$(steps "transcribed")" = "$transcriptions" ] || fail "the cancelled dictation was transcribed"
[ "$(steps "pasted\|copied only")" = "$pastes" ] || fail "the cancelled dictation was pasted"
[ -s "$session/field.txt" ] && fail "the text field changed: $(cat "$session/field.txt")"
"$helper" clipboard-wait "murmeli-test-marker" 1 || fail "the clipboard changed"
echo "ok   lock during a hold: cancelled, nothing transcribed or pasted"

# Right Control is pressed without a release below; let go of it if the check stops before the next hold does.
pressed=0
check_cleanup() { if [ "$pressed" = 1 ]; then keys hold 0 || true; fi; }

step="wake after a lost release"
send_command wake
recordings="$(steps "recording started")"
locks="$(steps "cancelled: screen locked")"
# Right Control goes down and never up, as when the lock swallows the release (#11).
keys press || fail "the key helper failed"
pressed=1
wait_step "recording started" 5 "$recordings" || fail "the press did not start a recording within 5 s"
send_command lock
wait_step "cancelled: screen locked" 3 "$locks" || fail "the lock did not cancel the dictation"
send_command wake
sleep 0.5
recordings="$(steps "recording started")"
pastes="$(steps "pasted\|copied only")"
"$helper" clipboard-mark "murmeli-test-marker"
"$helper" frontmost "$TARGET_ID" || fail "see above"
keys hold "$(echo "$clip_seconds - 0.2" | bc)" &
hold_pid=$!
wait_step "recording started" 5 "$recordings" || fail "after the wake the first hold did not start a recording"
wait "$hold_pid" || fail "the key helper failed"
hold_pid=""
pressed=0
wait_step "pasted\|copied only" 20 "$pastes" || fail "nothing was pasted within 20 s after the wake"
[ "$(steps "recording started")" = "$((recordings + 1))" ] || fail "expected one recording after the wake, saw $(( $(steps "recording started") - recordings ))"
sleep 0.5
text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt")"
for word in "${expected[@]}"; do
  [[ " $text " =~ [^a-z]$word[^a-z] ]] || fail "missing $word in the text field: $(cat "$session/field.txt")"
done
"$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
echo "ok   wake after a lost release: the first hold records and pastes"

step="another input during a hold"
rm -f "$session/field.txt"
sleep 0.6
recordings="$(steps "recording started")"
pastes="$(steps "pasted\|copied only")"
"$helper" frontmost "$TARGET_ID" || fail "see above"
keys hold "$(echo "$clip_seconds + 0.6" | bc)" &
hold_pid=$!
wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
sleep 1.5
send_command input
wait "$hold_pid" || fail "the key helper failed"
hold_pid=""
wait_step "pasted\|copied only" 20 "$pastes" || fail "nothing was pasted within 20 s after the input changed"
[ "$(steps "recording started")" = "$((recordings + 1))" ] || fail "the changed input started another recording"
sleep 0.5
text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt")"
for word in "${expected[@]}"; do
  [[ " $text " =~ [^a-z]$word[^a-z] ]] || fail "missing $word after the input changed: $(cat "$session/field.txt")"
done
echo "ok   another input during a hold: every word pasted"

step="input gone during a hold"
rm -f "$session/field.txt"
sleep 0.6
recordings="$(steps "recording started")"
pastes="$(steps "pasted\|copied only")"
"$helper" frontmost "$TARGET_ID" || fail "see above"
keys hold 7 &
hold_pid=$!
wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
sleep 2.2
send_command input gone
wait_step "pasted\|copied only" 20 "$pastes" || fail "what was said before the input went was not pasted within 20 s"
wait "$hold_pid" || fail "the key helper failed"
hold_pid=""
send_command input back
sleep 0.5
text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt")"
[[ " $text " =~ [^a-z]quarterly[^a-z] ]] || fail "missing quarterly, said before the input went: $(cat "$session/field.txt")"
echo "ok   input gone during a hold: what was said is pasted"

step="no microphone"
send_command quit
for _ in $(seq 1 50); do kill -0 "$app_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$app_pid" 2>/dev/null && fail "quit did not end the test build"
app_pid=""
rm -f "$session/field.txt"
sleep 0.6
start_test_build --test-no-microphone
wait_model 240
for attempt in 1 2; do
  messages="$(steps "message no microphone")"
  recordings="$(steps "recording started")"
  "$helper" frontmost "$TARGET_ID" || fail "see above"
  keys hold 1 || fail "the key helper failed"
  wait_step "message no microphone" 3 "$messages" || fail "hold $attempt did not say no microphone"
  line="$(grep "^message no microphone" "$session/steps.log" | tail -1)"
  [ "$line" = "message no microphone, overlay on screen" ] || fail "hold $attempt: $line"
  [ "$(steps "recording started")" = "$recordings" ] || fail "hold $attempt started a recording without a microphone"
  # The message stays 2.6 s; the second hold must show a pill of its own, not the first one's.
  sleep 3
done
[ -s "$session/field.txt" ] && fail "something was pasted without a microphone: $(cat "$session/field.txt")"
echo "ok   no microphone: both holds say so with the pill on screen, nothing recorded or pasted"

check_owner_data
echo "All lock, wake and microphone checks passed"
