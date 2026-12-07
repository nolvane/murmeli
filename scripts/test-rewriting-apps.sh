#!/usr/bin/env bash
# Rewriting by app end to end (#95, D-43): the test build with rewriting on (`--test-rewriting-by-app`: an app rule for the
# second stand-in, formal; a website rule for rewrite-test.example, short; notes style formal) dictates the English
# clip into three stand-in apps and records one voice note:
#   no rule, plain field            -> "rewriting: no rule", pasted as dictated
#   app rule, plain and web field   -> "rewritten formal"
#   stand-in browser, web field     -> "rewriting: website rule", "rewritten short"
#   voice note                      -> "note rewritten, title by the model", one file, nothing pasted
# Each case checks the key words in the field, the clipboard, and that no step held the main thread over 50 ms
# while the model worked (D-31). A rewrite sent back or too slow fails with its reason. The step log holds no
# dictated text. Release stage; needs what scripts/test-dictation.sh needs, plus the rewriting model in Murmeli's
# Models folder (scripts/test-rewriting.sh downloads it).
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="rewriting by app"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

# shellcheck source=scripts/test-stand-ins.sh
source scripts/test-stand-ins.sh

start_test_build --test-rewriting-by-app
step="rewriting model"
grep -q "^rewriting model missing" "$session/steps.log" && fail "the test build found no rewriting model"
wait_step "rewriting model loaded\|rewriting model failed" 60 || fail "the rewriting model was not loaded within 60 s"
grep -q "^rewriting model failed" "$session/steps.log" && fail "the rewriting model could not be loaded"
echo "ok   $(grep "^rewriting model loaded" "$session/steps.log")"
wait_model 240

open_stand_in "$target_app" "$session/none.txt"
open_stand_in "$rule_app" "$session/rule.txt"
open_stand_in "$web_app" "$session/web.txt"
sleep 1

dictate_into "no rule, plain field" "$TARGET_ID" "$session/none.txt" plain
echo "$case_lines" | grep -q "^rewriting: no rule" || fail "the app without a rule did not say no rule"
echo "$case_lines" | grep -qE "^(rewritten|not rewritten)" && fail "the app without a rule went to the model"
echo "ok   no rule: pasted as dictated: $(cat "$session/none.txt")"

dictate_into "app rule, plain field" "$RULE_ID" "$session/rule.txt" plain
expect_rewritten formal
echo "ok   app rule, plain field: $(echo "$case_lines" | grep "^rewritten")"

# WebKit builds its page for Accessibility on demand; ask for it before pasting into the web field.
step="app rule, web field: page"
rm -f "$session/rule.txt.focused"
echo web >"$session/rule.txt.focus"
for _ in $(seq 1 50); do [ -f "$session/rule.txt.focused" ] && break; sleep 0.1; done
"$helper" frontmost "$RULE_ID" || fail "see above"
hosts="$(steps "page host")"
send_command page-host rewrite-test.example
wait_step "page host" 8 "$hosts" || fail "no page host line within 8 s"
dictate_into "app rule, web field" "$RULE_ID" "$session/rule.txt" web
expect_rewritten formal
echo "ok   app rule, web field: $(echo "$case_lines" | grep "^rewritten")"

# WebKit builds its page for Accessibility on demand: the host must read before the case (D-40).
step="website rule, page host"
rm -f "$session/web.txt.focused"
echo web >"$session/web.txt.focus"
for _ in $(seq 1 50); do [ -f "$session/web.txt.focused" ] && break; sleep 0.1; done
"$helper" frontmost "$WEB_ID" || fail "see above"
hosts="$(steps "page host")"
send_command page-host rewrite-test.example
wait_step "page host" 8 "$hosts" || fail "no page host line within 8 s"
host_line="$(grep "^page host" "$session/steps.log" | tail -1)"
[ "$host_line" = "page host read yes, matches yes" ] || fail "the stand-in's page host was not read: $host_line"
dictate_into "website rule, web field" "$WEB_ID" "$session/web.txt" web
echo "$case_lines" | grep -q "^rewriting: website rule" || fail "the website rule was not used (the page's host was not read)"
expect_rewritten short
echo "ok   website rule: $(echo "$case_lines" | grep "^rewritten")"

# Voice notes (#85, D-42) with rewriting on. $1: the expected start of the note line. One file more each time,
# with the key words, nothing pasted, the clipboard kept.
notes_dir="$session/Notes"
record_note() {
local expected_line=$1 count
mkdir -p "$notes_dir"
count="$(find "$notes_dir" -name '*.md' | wc -l | tr -d ' ')"
before="$(wc -l <"$session/steps.log")"
saved="$(steps "note saved")"
rm -f "$session/none.txt"
sleep 0.6
"$helper" clipboard-mark "murmeli-test-marker"
"$helper" frontmost "$TARGET_ID" || fail "see above"
recordings="$(steps "recording started")"
keys note || fail "the key helper failed"
wait_step "recording started" 5 "$recordings" || fail "the note shortcut did not start a recording within 5 s"
sleep "$(echo "$clip_seconds - 0.2" | bc)"
keys note || fail "the key helper failed"
wait_step "note saved" 30 "$saved" || fail "no note was saved within 30 s"
case_lines="$(tail -n +"$((before + 1))" "$session/steps.log")"
note_line="$(echo "$case_lines" | grep -E "^note (as spoken|rewritten|not rewritten)" | tail -1 || true)"
[[ "$note_line" == "$expected_line"* ]] || fail "expected \"$expected_line\", the note said: $note_line"
[ "$(find "$notes_dir" -name '*.md' | wc -l | tr -d ' ')" = $((count + 1)) ] || fail "expected one note file more"
note_file="$(ls -t "$notes_dir"/*.md | head -1)"
note_text="$(tr '[:upper:]' '[:lower:]' <"$note_file")"
for word in "${expected[@]}"; do
  [[ " $note_text " =~ [^a-z]$word[^a-z] ]] || fail "missing $word in the note: $(cat "$note_file")"
done
[ -s "$session/none.txt" ] && fail "the note was pasted into the text field"
"$helper" clipboard-wait "murmeli-test-marker" 1 || fail "the note changed the clipboard"
check_main_thread
echo "ok   note: $note_line"
}
# Titled by the model, without a style: the title has the model to itself within its 4 s.
step="voice note, title"
send_command note-style none
record_note "note as spoken, title by the model"
# Rewritten in the notes style; its title may then be the first words, printed only.
step="voice note, style"
send_command note-style formal
record_note "note rewritten, title"

# Counts, styles and reasons only: none of the clip's words may be in the step log (CLAUDE.md, D-27).
step="step log"
for word in quarterly report team friday; do
  grep -qi "$word" "$session/steps.log" && fail "the step log holds dictated text (\"$word\")"
done
echo "ok   step log: no dictated or rewritten text"

step="owner's data"
[ "$(owner_state)" = "$owner_before" ] || fail "the owner's settings, history or model files changed during the test"
echo "All rewriting checks passed"
