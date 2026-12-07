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

REWRITE_MODEL="$OWNER_MODELS/Qwen3.5-4B-Q4_K_M.gguf"
[ -f "$REWRITE_MODEL" ] || fail "the rewriting model is not on this Mac: run scripts/test-rewriting.sh once, it downloads it (2.7 GB)"

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
expected=(quarterly report team friday)
main_thread_limit_ms=50

# The stand-ins: copies of the text field app under other bundle identifiers.
RULE_ID="io.github.nolvane.murmeli.test.rule"
WEB_ID="io.github.nolvane.murmeli.test.web"
stand_in() {
  local name=$1 id=$2 app="$session/$1.app"
  cp -R "$target_app" "$app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" -c "Set :CFBundleName $name" "$app/Contents/Info.plist"
  echo "$app"
}
rule_app="$(stand_in "Rule Target" "$RULE_ID")"
web_app="$(stand_in "Web Target" "$WEB_ID")"

start_test_build --test-rewriting-by-app
step="rewriting model"
grep -q "^rewriting model missing" "$session/steps.log" && fail "the test build found no rewriting model"
wait_step "rewriting model loaded\|rewriting model failed" 60 || fail "the rewriting model was not loaded within 60 s"
grep -q "^rewriting model failed" "$session/steps.log" && fail "the rewriting model could not be loaded"
echo "ok   $(grep "^rewriting model loaded" "$session/steps.log")"
wait_model 240

# Opens a stand-in ($1: app bundle) writing to $2 and keeps its process for the cleanup.
open_stand_in() {
  open -n "$1" --args "$2" 300
  for _ in $(seq 1 25); do [ -f "$2" ] && break; sleep 0.2; done
  [ -f "$2" ] || fail "the stand-in $(basename "$1") did not start"
  extra_pids="$extra_pids $(pgrep -f "$1/Contents/MacOS/dictation-target" | head -1 || true)"
}
open_stand_in "$target_app" "$session/none.txt"
open_stand_in "$rule_app" "$session/rule.txt"
open_stand_in "$web_app" "$session/web.txt"
sleep 1

# Dictates the clip into a stand-in. $1 case name, $2 bundle id, $3 field file, $4 plain or web.
# Leaves the case's step lines in $case_lines.
dictate_into() {
  local name=$1 id=$2 file=$3 field=$4 before pastes speak text missing
  step="$name"
  before="$(wc -l <"$session/steps.log")"
  pastes="$(steps "pasted\|copied only")"
  rm -f "$file" "$file.focused"
  sleep 0.6
  echo "$field" >"$file.focus"
  for _ in $(seq 1 50); do [ -f "$file.focused" ] && break; sleep 0.1; done
  [ -f "$file.focused" ] || fail "the $field field did not get the focus within 5 s"
  "$helper" clipboard-mark "murmeli-test-marker"
  "$helper" frontmost "$id" || fail "see above"
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  local recordings
  recordings="$(steps "recording started")"
  keys hold "$speak" &
  hold_pid=$!
  wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
  wait "$hold_pid" || fail "the key helper failed"
  hold_pid=""
  wait_step "pasted\|copied only" 30 "$pastes" || fail "nothing was pasted within 30 s"
  case "$(grep "^pasted\|^copied only" "$session/steps.log" | tail -1)" in
    "copied only"*) fail "the text was only copied: Murmeli Test has no Accessibility access" ;;
    "pasted without a text field") fail "the paste found no text field" ;;
  esac
  local deadline=$((SECONDS + 3))
  while :; do
    text="$(tr '[:upper:]' '[:lower:]' <"$file" 2>/dev/null || true)"
    missing=""
    for word in "${expected[@]}"; do [[ " $text " =~ [^a-z]$word[^a-z] ]] || missing="$missing $word"; done
    [ -z "$missing" ] && break
    [ "$SECONDS" -lt "$deadline" ] || fail "missing$missing in the $field field: $(cat "$file" 2>/dev/null)"
    sleep 0.2
  done
  "$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
  sleep 0.5
  case_lines="$(tail -n +"$((before + 1))" "$session/steps.log")"
  check_main_thread
}

# No main-thread step of the case over the limit; the longest is printed.
check_main_thread() {
  local busy
  busy="$(echo "$case_lines" | grep "^main thread" || true)"
  [ -n "$busy" ] && echo "     $step: longest $(echo "$busy" | awk '$(NF-1) + 0 >= max { max = $(NF-1) + 0; line = $0 } END { print line }')"
  echo "$busy" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
    && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(echo "$busy" | tr '\n' ';')"
  return 0
}

# The case's rewrite line must be "rewritten $1"; anything else fails with its reason.
expect_rewritten() {
  local line
  line="$(echo "$case_lines" | grep -E "^(rewritten|not rewritten)" | tail -1 || true)"
  [ -n "$line" ] || fail "no rewriting step: $(echo "$case_lines" | grep -E '^rewriting' | tr '\n' ';')"
  [[ "$line" == "rewritten $1 "* ]] || fail "$line"
  echo "$case_lines" | grep -q "^main thread rewriting" || fail "no main thread timing while rewriting"
}

dictate_into "no rule, plain field" "$TARGET_ID" "$session/none.txt" plain
echo "$case_lines" | grep -q "^rewriting: no rule" || fail "the app without a rule did not say no rule"
echo "$case_lines" | grep -qE "^(rewritten|not rewritten)" && fail "the app without a rule went to the model"
echo "ok   no rule: pasted as dictated: $(cat "$session/none.txt")"

dictate_into "app rule, plain field" "$RULE_ID" "$session/rule.txt" plain
expect_rewritten formal
echo "ok   app rule, plain field: $(echo "$case_lines" | grep "^rewritten")"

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
count="$(find "$notes_dir" -name '*.md' 2>/dev/null | wc -l | tr -d ' ')"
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
note_line="$(echo "$case_lines" | grep "^note " | tail -1 || true)"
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
