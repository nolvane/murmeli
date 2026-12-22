#!/usr/bin/env bash
# Mixed German and English model test (#114, part 1, D-58): German sentences with English terms ("History als File")
# and German sentences whose words sound like English ones ("Der Pfeil zeigt nach links"), spoken by a macOS voice and
# run through the built app (`Murmeli transcribe --languages de-CH,en`) in five variants, each as the app works once
# German is your main language (short clips get the German context sentence, D-13): before #114 part 2 (always the
# context sentence); today (a short clip of three words or more without it, D-88); without the context sentence; the
# English terms as dictionary words; and the terms with their German look-alikes as acoustic aliases.
# Prints every transcript with ok/FAIL per word and per variant the counts and the P90 added time.
# Fails only when the test set is incomplete or results are missing. Not part of Local CI: a measurement for the
# owner, kept to measure the rule of D-88 again.
# MIXED_CLIPS=<folder> runs the owner's own recordings in place of Anna's clips, <id>.m4a (or .wav, .aiff) named by
# the set's ids, so a run with and one without it compare the two; they stay in that folder, never in the repository.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh), the voice Anna (German) and the speech and keyword models.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }
SET=scripts/model-test/mixed-de-en.json

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 -I scripts/model-test/mixed.py check "$SET"
python3 -I scripts/model-test/mixed.py build "$SET" "$work"

# shellcheck source=scripts/voices.sh
source scripts/voices.sh
ANNA="$(voice Anna de_DE)"

# One clip per sentence: the owner's recording when MIXED_CLIPS has one, else Anna.
while IFS=$'\t' read -r id text; do
  clip=""
  for extension in m4a wav aiff; do
    if [ -n "${MIXED_CLIPS:-}" ] && [ -f "$MIXED_CLIPS/$id.$extension" ]; then clip="$MIXED_CLIPS/$id.$extension"; fi
  done
  if [ -z "$clip" ]; then
    clip="$work/$id.aiff"
    say -v "$ANNA" -o "$clip" "$text" </dev/null
  fi
  printf '%s\t%s\n' "$id" "$clip" >>"$work/clips.tsv"
done <"$work/sentences.tsv"

run_variant() {
  local variant=$1; shift
  while IFS=$'\t' read -r id clip; do
    local seconds text ms
    seconds="$(afinfo "$clip" | awk '/estimated duration/ {print $3}')"
    text="$("$BIN" transcribe "$clip" --languages de-CH,en --runs 2 "$@" 2>"$work/stderr.txt" </dev/null | tr '\n' ' ' || true)"
    ms="$(awk '/^run 2:/ {for (i = 1; i <= NF; i++) if ($i == "ms") print $(i - 1)}' "$work/stderr.txt")"
    [ -n "$ms" ] || { echo "no time for $variant $id:" >&2; cat "$work/stderr.txt" >&2; continue; }
    printf '%s\t%s\t%s\t%s\t%s\n' "$variant" "$id" "$seconds" "$ms" "${text% }" >>"$work/results.tsv"
  done <"$work/clips.tsv"
  echo "variant $variant done" >&2
}

run_variant before --context de --context-only
run_variant today --context de
run_variant no-context
# As measured for D-58: always the context sentence.
run_variant dictionary --context de --context-only --dictionary "$work/dictionary.txt"
run_variant sound-aliases --context de --context-only --dictionary "$work/dictionary.txt" --sound-aliases "$work/aliases.txt"

python3 -I scripts/model-test/mixed.py report "$SET" "$work/results.tsv"
