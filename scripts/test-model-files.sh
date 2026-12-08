#!/usr/bin/env bash
# Model files deleted while Murmeli runs, and after a restart (#94, #83, D-43). The test build runs on a clone of
# the owner's speech, keyword and rewriting models (`--test-model-folder`) with rewriting on (`--test-rewriting-by-app`)
# and a local mirror (`--test-model-mirror`) of a second clone:
#   1. a dictation into the app with a rule is rewritten, so rewriting really runs before anything is deleted;
#   2. the test folder's three models are deleted (each path proven inside the session folder first);
#   3. Settings → Languages says the files were deleted and "Show model files" is off;
#   4. a dictation into the app without a rule still pastes the words (the model stays in memory);
#   5. a dictation into the app with a rule is pasted as dictated, the key press finding the model gone, and
#      Settings → Rewriting says not downloaded;
#   6. after a restart the speech model comes back from the mirror (downloading, preparing, ready) and a dictation
#      works; the rewriting model stays not downloaded until quit, nothing downloads it by itself, and the app with
#      a rule gets the dictation as spoken.
# Release stage; needs what scripts/test-rewriting-apps.sh needs. Never touches the owner's model folder.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="model files deleted"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh
# shellcheck source=scripts/test-stand-ins.sh
source scripts/test-stand-ins.sh

step="model clone"
models="$session/models"
mirror_source="$session/mirror"
mkdir -p "$models"
for model in parakeet-ultra parakeet-ctc-110m-coreml; do
  model_clone "$model" "$models/$model"
  model_clone "$model" "$mirror_source/$model"
done
cp -c "$REWRITE_MODEL" "$models/" || fail "could not clone the rewriting model (an APFS clone, see the message above)"

step="mirror"
python3 -I scripts/model-mirror.py "$mirror_source" "$session/mirror.port" "$session/mirror.log" &
mirror_pid=$!
for _ in $(seq 1 50); do [ -s "$session/mirror.port" ] && break; sleep 0.1; done
[ -s "$session/mirror.port" ] || fail "the local model mirror did not start"
registry="http://127.0.0.1:$(cat "$session/mirror.port")"

start() {
  start_test_build --test-model-folder "$models" --test-model-mirror "$registry" --test-rewriting-by-app
}
start
step="rewriting model"
wait_step "rewriting model loaded\|rewriting model failed\|rewriting model missing" 60 \
  || fail "the rewriting model was not loaded within 60 s"
grep -q "^rewriting model loaded" "$session/steps.log" || fail "$(grep "^rewriting model" "$session/steps.log" | tail -1)"
wait_model 300

open_stand_in "$target_app" "$session/none.txt"
open_stand_in "$rule_app" "$session/rule.txt"
sleep 1

dictate_into "before: app rule" "$RULE_ID" "$session/rule.txt" plain
expect_rewritten formal
echo "ok   before deleting: $(echo "$case_lines" | grep "^rewritten")"

# Only paths inside the session folder are ever deleted.
step="delete"
session_real="$(cd "$session" && pwd -P)"
for path in "$models/parakeet-ultra" "$models/parakeet-ctc-110m-coreml" "$models/Qwen3.5-4B-Q4_K_M.gguf"; do
  real="$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")"
  [ -e "$real" ] || fail "nothing to delete at $path"
  [[ "$real" == "$session_real/"* ]] || fail "refusing to delete $real: it is outside the session folder"
  rm -rf "$real"
done
echo "ok   deleted the test copy's speech, keyword and rewriting models"

settings_line() {
  local count
  count="$(steps "settings $1")"
  send_command open-settings "$1"
  wait_step "settings $1" 5 "$count" || fail "Settings → $1 did not report within 5 s"
  send_command close-settings
  grep "^settings $1" "$session/steps.log" | tail -1
}
step="after deleting: Settings → Languages"
line="$(settings_line languages)"
[ "$line" = "settings languages: files deleted yes, show model files off" ] || fail "$line"
echo "ok   $line"

dictate_into "after deleting: no rule" "$TARGET_ID" "$session/none.txt" plain
echo "ok   after deleting, no rule: $(cat "$session/none.txt")"

dictate_into "after deleting: app rule" "$RULE_ID" "$session/rule.txt" plain
echo "$case_lines" | grep -q "^rewriting model absent at key press" || fail "the key press did not find the rewriting model gone"
echo "$case_lines" | grep -q "^rewritten" && fail "the dictation was rewritten without a model file"
step="after deleting: Settings → Rewriting"
line="$(settings_line rewriting)"
[ "$line" = "settings rewriting: not downloaded yes" ] || fail "$line"
echo "ok   after deleting, app rule: pasted as dictated; $line"

step="restart"
send_command quit
# Quitting unloads the speech model first, which can take several seconds.
for _ in $(seq 1 150); do kill -0 "$app_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$app_pid" 2>/dev/null && fail "quit did not end the test build within 15 s"
app_pid=""
start
grep -q "^rewriting model missing" "$session/steps.log" || fail "the rewriting model was not missing after the restart"
wait_model 300
order="$(grep -E '^model (downloading|preparing|ready)$' "$session/steps.log" | tr '\n' ',')"
[ "$order" = "model downloading,model preparing,model ready," ] || fail "the model states came in the wrong order: $order"
[ -d "$models/parakeet-ultra" ] || fail "the speech model is not back in the test folder"
grep -q '^404' "$session/mirror.log" && fail "the mirror could not answer: $(grep -m3 '^404' "$session/mirror.log" | tr '\n' ' ')"
echo "ok   restart: speech model downloaded from the mirror, prepared, ready"

dictate_into "after restart: no rule" "$TARGET_ID" "$session/none.txt" plain
echo "$case_lines" | grep -q "^rewriting: no rule" || fail "the app without a rule was not reported as having no rule"
echo "ok   after restart, no rule: $(cat "$session/none.txt")"
dictate_into "after restart: app rule" "$RULE_ID" "$session/rule.txt" plain
echo "$case_lines" | grep -q "^rewriting model absent at key press" || fail "the key press after the restart did not find the rewriting model absent"
echo "$case_lines" | grep -q "^rewritten" && fail "the dictation was rewritten without a model file"
step="after restart: Settings → Rewriting"
line="$(settings_line rewriting)"
[ "$line" = "settings rewriting: not downloaded yes" ] || fail "$line"
grep -qE "^rewriting model (downloading|verifying)" "$session/steps.log" && fail "the rewriting model started downloading by itself"
[ -e "$models/Qwen3.5-4B-Q4_K_M.gguf" ] && fail "the rewriting model came back without being asked for"
echo "ok   after restart, app rule: pasted as dictated, rewriting model not downloaded; $line"

step="owner's data"
[ "$(owner_state)" = "$owner_before" ] || fail "the owner's settings, history or model files changed during the test"
echo "All model file checks passed"
