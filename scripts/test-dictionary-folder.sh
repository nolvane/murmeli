#!/usr/bin/env bash
# Dictionary in a chosen folder (#96, D-25, D-43): the running test build chooses folders as Settings → General
# does (the `dictionary-folder` command, no panel), and the dictionary file there is edited as an editor saves it.
#   1. an empty folder (with a space in its name) gets a copy of the dictionary in use; the session's file stays;
#   2. a folder with its own dictionary: that one is used as it is, neither file changes;
#   3. a dictation, then the file there gets "quarterly -> Zentrovar": the reload shows before any key is sent,
#      the word boosting list grows by one, and the next dictation has "Zentrovar" for "quarterly", counted once as
#      an applied replacement (#109);
#   4. import and export (#110, D-57): the export is the folder's file as it is; an import adds only what is missing,
#      says how many, and the word boosting list grows; the same file again adds nothing; a read-only dictionary
#      and a file that is not text add nothing and say why;
#   5. a folder that does not exist is reported unreachable, nothing is created, the dictionary in use and the
#      dictionary's counters stay, and an import then adds nothing.
# Step lines hold counts and states only, never a word. Release stage; needs what scripts/test-dictation.sh needs.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="dictionary folder"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"
main_thread_limit_ms=50

# The session's own dictionary: one term, so a copy is recognisable.
printf 'Murmelbrett\n' >"$session/Dictionary.txt"
own_sum="$(shasum -a 256 "$session/Dictionary.txt")"

start_test_build
wait_model 240
start_target

last_line() { grep "^$1" "$session/steps.log" | tail -1; }
folder_command() {
  local count
  count="$(steps "dictionary folder")"
  send_command dictionary-folder "$1"
  wait_step "dictionary folder" 5 "$count" || fail "the dictionary-folder command did not answer within 5 s"
}

step="empty folder"
empty="$session/Empty share"
mkdir -p "$empty"
folder_command "$empty"
line="$(last_line "dictionary folder")"
[ "$line" = "dictionary folder copied" ] || fail "$line"
cmp -s "$empty/Dictionary.txt" "$session/Dictionary.txt" || fail "the folder's dictionary is not a copy of the one in use"
[ "$(shasum -a 256 "$session/Dictionary.txt")" = "$own_sum" ] || fail "the session's own dictionary changed"
echo "ok   empty folder: a copy of the dictionary in use"

step="folder with its own dictionary"
shared="$session/Shared dictionary"
mkdir -p "$shared"
printf 'Kalbsrolle\nWunderbach\n' >"$shared/Dictionary.txt"
shared_sum="$(shasum -a 256 "$shared/Dictionary.txt")"
dictionaries="$(steps "dictionary 2 terms 0 replacements")"
# The session's own dictionary has one term, so startup already logged "vocabulary active 1".
vocabularies="$(steps "vocabulary active 2$")"
folder_command "$shared"
line="$(last_line "dictionary folder")"
[ "$line" = "dictionary folder used existing" ] || fail "$line"
wait_step "dictionary 2 terms 0 replacements" 3 "$dictionaries" || fail "the folder's dictionary is not in use: $(last_line "dictionary [0-9]")"
[ "$(shasum -a 256 "$shared/Dictionary.txt")" = "$shared_sum" ] || fail "the folder's own dictionary changed"
[ "$(shasum -a 256 "$session/Dictionary.txt")" = "$own_sum" ] || fail "the session's own dictionary changed"
echo "ok   folder with its own dictionary: used as it is"
wait_step "vocabulary active 2$" 30 "$vocabularies" || fail "the folder's word boosting list was not loaded within 30 s: $(last_line "vocabulary")"

# One push-to-talk dictation into the text field; leaves the text in $text (lower case).
dictate() {
  local recordings pastes speak
  rm -f "$session/field.txt"
  sleep 0.6
  "$helper" clipboard-mark "murmeli-test-marker"
  "$helper" frontmost "$TARGET_ID" || fail "see above"
  speak="$(echo "$clip_seconds - 0.2" | bc)"
  recordings="$(steps "recording started")"
  pastes="$(steps "pasted\|copied only")"
  keys hold "$speak" &
  hold_pid=$!
  wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
  wait "$hold_pid" || fail "the key helper failed"
  hold_pid=""
  wait_step "pasted\|copied only" 20 "$pastes" || fail "nothing was pasted within 20 s"
  sleep 0.5
  text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt")"
  "$helper" clipboard-wait "murmeli-test-marker" 3 || fail "see above"
}

step="dictation before the edit"
dictate
[[ " $text " =~ [^a-z]quarterly[^a-z] ]] || fail "missing quarterly in the text field: $(cat "$session/field.txt")"
[[ "$text" == *zentrovar* ]] && fail "the made-up name is there before the edit"
echo "ok   before the edit: $(cat "$session/field.txt")"

# Saved as an editor saves it: a new file renamed over the old one.
step="edit"
# A snippet goes with the folder's file too (#108), and is never boosted: the list still grows only by the rule.
reloads="$(steps "dictionary 2 terms 1 replacements 1 snippets")"
printf 'Kalbsrolle\nWunderbach\nquarterly -> Zentrovar\nmy email => name@example.com\n' >"$shared/.Dictionary.txt.new"
mv "$shared/.Dictionary.txt.new" "$shared/Dictionary.txt"
wait_step "dictionary 2 terms 1 replacements 1 snippets" 3 "$reloads" || fail "the edit was not reloaded within 3 s: $(last_line "dictionary [0-9]")"
deadline=$((SECONDS + 30))
until [ "$(last_line "vocabulary")" = "vocabulary active 3" ]; do
  [ "$SECONDS" -lt "$deadline" ] || fail "the word boosting list did not grow from 2 to 3 within 30 s: $(last_line "vocabulary")"
  sleep 0.2
done
echo "ok   edit: reloaded before any key, word boosting list 2 -> 3"

step="dictation after the edit"
dictate
[[ "$text" == *zentrovar* ]] || fail "the replacement was not applied: $(cat "$session/field.txt")"
[[ " $text " =~ [^a-z]quarterly[^a-z] ]] && fail "quarterly is still there: $(cat "$session/field.txt")"
[ "$(shasum -a 256 "$session/Dictionary.txt")" = "$own_sum" ] || fail "the edit reached the session's own dictionary"
echo "ok   after the edit: $(cat "$session/field.txt")"

# How often each entry was used (#109): the replacement counts once, and its counter is kept.
step="usage counts"
line="$(last_line "dictionary usage [0-9]")"
[[ "$line" =~ " 1 replacements, " ]] || fail "the applied replacement was not counted once: $line"
stored="$(last_line "dictionary usage stored")"
[ "${stored##* }" -ge 1 ] 2>/dev/null || fail "no counter was stored: $stored"
echo "ok   usage counts: $line"

# Import and export (#110, D-57) through the test commands, as the main window's Dictionary does without the panels.
transfer_command() {
  local name="$1" count
  shift
  count="$(steps "dictionary $name")"
  send_command "dictionary-$name" "$1"
  wait_step "dictionary $name" 10 "$count" || fail "the dictionary-$name command did not answer within 10 s"
  line="$(last_line "dictionary $name")"
}

step="export"
transfer_command export "$session/Exported dictionary.txt"
[ "$line" = "dictionary export done" ] || fail "$line"
cmp -s "$session/Exported dictionary.txt" "$shared/Dictionary.txt" || fail "the export is not the dictionary file as it is"
echo "ok   export: the dictionary file as it is"

step="import"
printf '# Their words\nkalbsrolle\nTrovanskel\n\nQuarterly -> Quartalsbericht\nmy signature => Best regards\n' >"$session/Import me.txt"
reloads="$(steps "dictionary 3 terms 1 replacements 2 snippets")"
transfer_command import "$session/Import me.txt"
[ "$line" = "dictionary import added 2 duplicates 2 invalid 0" ] || fail "$line"
wait_step "dictionary 3 terms 1 replacements 2 snippets" 3 "$reloads" || fail "the import was not reloaded within 3 s: $(last_line "dictionary [0-9]")"
grep -q "Their words" "$shared/Dictionary.txt" && fail "the imported file's comment was added"
grep -q "Quartalsbericht" "$shared/Dictionary.txt" && fail "an imported rule replaced the one already there"
head -4 "$shared/Dictionary.txt" | cmp -s - <(printf 'Kalbsrolle\nWunderbach\nquarterly -> Zentrovar\nmy email => name@example.com\n') \
  || fail "the lines already in the dictionary changed"
deadline=$((SECONDS + 30))
until [ "$(last_line "vocabulary")" = "vocabulary active 4" ]; do
  [ "$SECONDS" -lt "$deadline" ] || fail "the word boosting list did not grow from 3 to 4 within 30 s: $(last_line "vocabulary")"
  sleep 0.2
done
echo "ok   import: 2 added, 2 already there, word boosting list 3 -> 4"

step="import again"
imported_sum="$(shasum -a 256 "$shared/Dictionary.txt")"
transfer_command import "$session/Import me.txt"
[ "$line" = "dictionary import added 0 duplicates 4 invalid 0" ] || fail "$line"
[ "$(shasum -a 256 "$shared/Dictionary.txt")" = "$imported_sum" ] || fail "importing the same file again changed the dictionary"
echo "ok   import again: nothing added"

step="import into a read-only dictionary"
printf 'Brennholzig\n' >"$session/New word.txt"
chmod 444 "$shared/Dictionary.txt"
transfer_command import "$session/New word.txt"
chmod 644 "$shared/Dictionary.txt"
[ "$line" = "dictionary import failed read-only" ] || fail "$line"
[ "$(shasum -a 256 "$shared/Dictionary.txt")" = "$imported_sum" ] || fail "a read-only dictionary changed"
echo "ok   read-only: nothing added, says why"

step="import a file that is not text"
printf '\xff\xfe\x00\x01\x02' >"$session/Picture.txt"
transfer_command import "$session/Picture.txt"
[ "$line" = "dictionary import failed not text" ] || fail "$line"
[ "$(shasum -a 256 "$shared/Dictionary.txt")" = "$imported_sum" ] || fail "a file that is not text changed the dictionary"
echo "ok   not text: nothing added, says why"

step="missing folder"
dictionaries="$(steps "dictionary [0-9]")"
folder_command "$session/Unplugged"
line="$(last_line "dictionary folder")"
[ "$line" = "dictionary folder unreachable" ] || fail "$line"
[ -e "$session/Unplugged" ] && fail "a missing folder was created"
sleep 1
[ "$(steps "dictionary [0-9]")" = "$dictionaries" ] || fail "the dictionary in use changed: $(last_line "dictionary [0-9]")"
[ "$(last_line "dictionary usage stored")" = "$stored" ] || fail "counters were lost: $(last_line "dictionary usage stored")"
echo "ok   missing folder: unreachable, nothing created, the dictionary in use stays"

# The chosen folder itself goes away (a drive unplugged): the failed choice above kept it in use.
step="import while the folder is missing"
mv "$shared" "$session/Unplugged share"
transfer_command import "$session/New word.txt"
mv "$session/Unplugged share" "$shared"
[ "$line" = "dictionary import failed unreachable" ] || fail "$line"
[ "$(shasum -a 256 "$shared/Dictionary.txt")" = "$imported_sum" ] || fail "the dictionary changed while its folder was gone"
echo "ok   import while the folder is missing: nothing added, says why"

step="step log"
for word in murmelbrett kalbsrolle wunderbach zentrovar quarterly report friday trovanskel quartalsbericht brennholzig; do
  grep -qi "$word" "$session/steps.log" && fail "the step log holds a dictionary word or dictated text (\"$word\")"
done
grep "^main thread" "$session/steps.log" | awk -v limit="$main_thread_limit_ms" '$(NF-1) > limit { found = 1 } END { exit found ? 0 : 1 }' \
  && fail "the main thread was busy for longer than $main_thread_limit_ms ms: $(grep "^main thread" "$session/steps.log" | sort -k4 -n | tail -1)"
echo "ok   step log: counts and states only"

step="owner's data"
[ "$(owner_state)" = "$owner_before" ] || fail "the owner's settings, history or model files changed during the test"
echo "All dictionary folder checks passed"
