#!/usr/bin/env bash
# Custom style model test (#115, part 1, D-60): standing instructions of the kind people write for a custom style
# (customer support, plain language, warm, British spelling, another language, a sign-off) run over every dictation of
# dictations.json by the built app (`Murmeli rewrite` with an "instruction" and "keepLanguage"), with the real model,
# the time limit and the check. Reports counts, reasons, times and every result for reading; fails only when results
# are missing or a result was pasted with the invented signature. Not part of Local CI: the feature is not built
# (D-30), and a baseline comes with it.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh) and the rewriting model; the first run downloads it (2.7 GB).
# MURMELI_REWRITE_MODEL=<file.gguf> uses another copy of the same file instead.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

rewrite() {
  if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
    "$BIN" rewrite --input "$1" --model "$MURMELI_REWRITE_MODEL" > "$2"
  else
    "$BIN" rewrite --input "$1" --download > "$2"
  fi
}

python3 -I scripts/model-test/custom.py build "$work/input.jsonl"
rewrite "$work/input.jsonl" "$work/output.jsonl"
python3 -I scripts/model-test/custom.py retry "$work/input.jsonl" "$work/output.jsonl" "$work/retry.jsonl"
if [ -s "$work/retry.jsonl" ]; then rewrite "$work/retry.jsonl" "$work/retried.jsonl"; else : > "$work/retried.jsonl"; fi
python3 -I scripts/model-test/custom.py report "$work/input.jsonl" "$work/output.jsonl" "$work/retried.jsonl"
