#!/usr/bin/env bash
# Read aloud end to end (#132, D-72): the test build (read aloud on ⌃⌥⇧F16, silent) and the text field app:
#   1. selected text is read ("reading aloud <n> characters"), the clipboard stays as it was, a second press stops;
#   2. Esc stops the reading;
#   3. nothing selected says so, reads nothing and leaves the clipboard alone;
#   4. a dictation started while reading stops the reading before the recording starts, and is pasted as usual;
#   5. the step log holds counts only, none of the read words.
# Release stage; needs what scripts/test-dictation.sh needs.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="read aloud"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
sentence="Murmeli reads this sentence aloud for the check."

start_test_build
wait_model 240
start_target

# Puts $1 into the field, all of it selected (empty: nothing selected), and brings the field to the front.
select_text() {
  rm -f "$session/field.txt.selected"
  printf '%s' "$1" >"$session/field.txt.select"
  for _ in $(seq 1 50); do [ -f "$session/field.txt.selected" ] && break; sleep 0.1; done
  [ -f "$session/field.txt.selected" ] || fail "the text field did not select the text within 5 s"
  "$helper" frontmost "$TARGET_ID" || fail "see above"
  sleep 0.3
}

step="selected text"
select_text "$sentence"
"$helper" clipboard-mark "murmeli-test-marker"
readings="$(steps "reading aloud")"
ends="$(steps "reading ended")"
keys read-aloud || fail "the key helper failed"
wait_step "reading aloud" 5 "$readings" || fail "nothing was read within 5 s: $(grep '^read aloud' "$session/steps.log" | tail -1 || true)"
line="$(grep "^reading aloud" "$session/steps.log" | tail -1)"
[ "$line" = "reading aloud ${#sentence} characters" ] || fail "expected ${#sentence} characters: $line"
"$helper" clipboard-wait "murmeli-test-marker" 1 || fail "the clipboard changed"
keys read-aloud || fail "the key helper failed"
wait_step "reading ended" 3 "$ends" || fail "a second press did not stop the reading"
echo "ok   selected text: $line, clipboard unchanged, a second press stops"

step="Esc stops"
select_text "$sentence"
readings="$(steps "reading aloud")"
ends="$(steps "reading ended")"
keys read-aloud || fail "the key helper failed"
wait_step "reading aloud" 5 "$readings" || fail "nothing was read within 5 s"
keys escape || fail "the key helper failed"
wait_step "reading ended" 3 "$ends" || fail "Esc did not stop the reading"
echo "ok   Esc stops the reading"

step="nothing selected"
select_text ""
"$helper" clipboard-mark "murmeli-test-marker"
nothing="$(steps "read aloud: nothing selected")"
readings="$(steps "reading aloud")"
keys read-aloud || fail "the key helper failed"
wait_step "read aloud: nothing selected" 5 "$nothing" || fail "no notice for nothing selected"
[ "$(steps "reading aloud")" = "$readings" ] || fail "something was read with nothing selected"
"$helper" clipboard-wait "murmeli-test-marker" 1 || fail "the clipboard changed"
echo "ok   nothing selected: a notice, nothing read, clipboard unchanged"

step="dictation while reading"
select_text "$sentence"
readings="$(steps "reading aloud")"
keys read-aloud || fail "the key helper failed"
wait_step "reading aloud" 5 "$readings" || fail "nothing was read within 5 s"
before="$(wc -l <"$session/steps.log")"
recordings="$(steps "recording started")"
pastes="$(steps "pasted\|copied only")"
keys hold "$(echo "$clip_seconds - 0.2" | bc)" || fail "the key helper failed"
wait_step "recording started" 5 "$recordings" || fail "the dictation did not start"
wait_step "pasted\|copied only" 30 "$pastes" || fail "the dictation was not pasted within 30 s"
case_lines="$(tail -n +"$((before + 1))" "$session/steps.log")"
first="$(echo "$case_lines" | grep -nE "^(reading ended|recording started)" | head -1 | cut -d: -f2-)"
[ "$first" = "reading ended" ] || fail "the reading did not end before the recording started: $(echo "$case_lines" | tr '\n' ';')"
grep -qi "quarterly" "$session/field.txt" || fail "the dictation was not pasted: $(cat "$session/field.txt")"
echo "ok   a dictation stops the reading first and is pasted: $(cat "$session/field.txt")"

step="step log"
for word in "$sentence" "Murmeli reads" sentence "aloud for" check.; do
  grep -qiF "$word" "$session/steps.log" && fail "the step log holds read text (\"$word\")"
done
echo "ok   step log: counts only"

step="owner's data"
[ "$(owner_state)" = "$owner_before" ] || fail "the owner's settings, history or model files changed during the test"
echo "All read aloud checks passed"
