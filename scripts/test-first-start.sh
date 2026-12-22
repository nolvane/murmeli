#!/usr/bin/env bash
# First start with no models (#93, D-43): the test build starts with an empty model folder and downloads the
# speech and keyword models from a local mirror on 127.0.0.1 (a clone of the owner's models), never from the
# internet. The step log must go downloading, preparing, ready in that order, every model file must come from the
# mirror, and a dictation must then land in the text field. A second start with the mirror stopped must fail
# within its limit, naming the missing model folders. Release stage; needs what scripts/test-dictation.sh needs.
set -euo pipefail

cd "$(dirname "$0")/.."
CHECK="first start"
# shellcheck source=scripts/test-session.sh
source scripts/test-session.sh

# The mirror's source: an instant APFS clone of the owner's speech and keyword models.
mirror_source="$session/mirror"
step="model clone"
model_clone parakeet-ultra "$mirror_source/parakeet-ultra"
model_clone parakeet-ctc-110m-coreml "$mirror_source/parakeet-ctc-110m-coreml"

start_mirror() {
  step="mirror"
  rm -f "$session/mirror.port"
  python3 -I scripts/model-mirror.py "$mirror_source" "$session/mirror.port" "$session/mirror.log" &
  mirror_pid=$!
  for _ in $(seq 1 50); do [ -s "$session/mirror.port" ] && break; sleep 0.1; done
  [ -s "$session/mirror.port" ] || fail "the local model mirror did not start"
  registry="http://127.0.0.1:$(cat "$session/mirror.port")"
}

# Both folders' files with their sizes, hidden files (Finder's, FluidAudio's marker) and partial downloads aside.
model_lists() {
  (cd "$mirror_source" && find . -type f ! -name '.*' -exec stat -f '%z %N' {} + | sort) >"$session/source.list"
  (cd "$models" && find . -type f ! -name '.*' ! -name '*.partial' -exec stat -f '%z %N' {} + | sort) \
    >"$session/models.list" 2>/dev/null || true
}
# Files of the mirror's source that the test folder lacks (or has with another size).
missing_files() {
  model_lists
  comm -23 "$session/source.list" "$session/models.list" | awk '{ print $2 }' | head -5 | tr '\n' ' '
}
# Files of the test folder that are not in the mirror's source: they came from somewhere else.
extra_files() {
  model_lists
  comm -13 "$session/source.list" "$session/models.list" | awk '{ print $2 }' | head -5 | tr '\n' ' '
}
# The mirror's top-level model folders that the test folder lacks.
missing_folders() {
  local name out=""
  for name in $(ls "$mirror_source"); do [ -d "$models/$name" ] || out="$out$name "; done
  echo "$out"
}
no_404() {
  if grep -q '^404' "$session/mirror.log"; then
    fail "the mirror could not answer: $(grep -m3 '^404' "$session/mirror.log" | tr '\n' ' ')"
  fi
}

# A made-up term, so the keyword model for dictionary words is downloaded from the mirror too.
echo "Zentrovar" >"$session/Dictionary.txt"

source scripts/voices.sh
DANIEL="$(voice Daniel en_GB)"
say -v "$DANIEL" -o "$session/clip.aiff" "Please send the quarterly report to the whole team by Friday."
clip_seconds="$(afinfo "$session/clip.aiff" | awk '/estimated duration/ { print $3 }')"

models="$session/models"
mkdir -p "$models"
start_mirror
start_test_build --test-model-folder "$models" --test-model-mirror "$registry"

step="model download"
deadline=$((SECONDS + 240))
until grep -q "^model ready$" "$session/steps.log"; do
  if grep -q "^model failed$" "$session/steps.log"; then
    fail "the speech model could not be loaded from the mirror; missing: $(missing_files)$(grep -m3 '^404' "$session/mirror.log" | tr '\n' ' ')"
  fi
  [ "$SECONDS" -lt "$deadline" ] || fail "the speech model was not ready within 240 s; missing: $(missing_files)"
  sleep 0.2
done
order="$(grep -E '^model (downloading|preparing|ready)$' "$session/steps.log" | tr '\n' ',')"
[ "$order" = "model downloading,model preparing,model ready," ] \
  || fail "the model states came in the wrong order: $order"
no_404
echo "ok   model: downloaded from the mirror, prepared, ready"

start_target
step="dictation"
recordings="$(steps "recording started")"
pastes="$(steps "pasted\|copied only")"
"$helper" frontmost "$TARGET_ID" || fail "see above"
keys hold "$(echo "$clip_seconds - 0.2" | bc)" &
hold_pid=$!
wait_step "recording started" 5 "$recordings" || fail "the shortcut did not start a recording within 5 s"
wait "$hold_pid" || fail "the key helper failed"
hold_pid=""
wait_step "pasted\|copied only" 20 "$pastes" || fail "nothing was pasted within 20 s"
text="$(tr '[:upper:]' '[:lower:]' <"$session/field.txt")"
for word in quarterly report friday; do
  [[ " $text " =~ [^a-z]$word[^a-z] ]] || fail "missing $word in the text field: $(cat "$session/field.txt")"
done
echo "ok   dictation after the first start: $(cat "$session/field.txt")"

step="keyword model"
deadline=$((SECONDS + 60))
until [ -z "$(missing_files)" ]; do
  [ "$SECONDS" -lt "$deadline" ] || fail "these model files did not come from the mirror within 60 s: $(missing_files)"
  sleep 0.5
done
grep -q "parakeet-ctc-110m-coreml/resolve" "$session/mirror.log" || fail "the keyword model was not downloaded from the mirror"
# Every file at a fixed version, never whatever the repository holds that day (D-153).
if grep '^200 .*/resolve/' "$session/mirror.log" | grep -vE '/resolve/[0-9a-f]{40}/' | grep -q .; then
  fail "a model file was asked for without a fixed version: $(grep '^200 .*/resolve/' "$session/mirror.log" | grep -vE '/resolve/[0-9a-f]{40}/' | head -1)"
fi
[ -z "$(extra_files)" ] || fail "these model files did not come from the mirror: $(extra_files)"
no_404
echo "ok   every model file came from the mirror ($(grep -c '^200 .*resolve' "$session/mirror.log") files)"

step="commands"
echo "nonsense" >>"$session/commands"
wait_step "command nonsense unknown" 5 || fail "an unknown command was not reported as unknown"
send_command quit
for _ in $(seq 1 50); do kill -0 "$app_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$app_pid" 2>/dev/null && fail "quit did not end the test build"
app_pid=""
[ -n "$target_pid" ] && kill "$target_pid" 2>/dev/null || true
target_pid=""
echo "ok   commands: unknown reported, quit ends the test build"

# The mirror stopped and a new empty folder: the model must fail within the limit, never hang or go online.
step="mirror stopped"
kill "$mirror_pid" 2>/dev/null || true
wait "$mirror_pid" 2>/dev/null || true
mirror_pid=""
models="$session/models-offline"
mkdir -p "$models"
started=$SECONDS
start_test_build --test-model-folder "$models" --test-model-mirror "$registry"
deadline=$((SECONDS + 120))
until grep -q "^model failed$" "$session/steps.log"; do
  grep -q "^model ready$" "$session/steps.log" && fail "the model got ready with the mirror stopped"
  [ "$SECONDS" -lt "$deadline" ] || fail "with the mirror stopped the model neither failed nor got ready within 120 s"
  sleep 0.2
done
[ -n "$(missing_files)" ] || fail "with the mirror stopped the model files still arrived"
echo "ok   mirror stopped: model failed after $((SECONDS - started)) s, missing: $(missing_folders)"
send_command quit
for _ in $(seq 1 50); do kill -0 "$app_pid" 2>/dev/null || break; sleep 0.1; done
kill -0 "$app_pid" 2>/dev/null && fail "quit did not end the second test build"
app_pid=""

check_owner_data
echo "All first start checks passed"
