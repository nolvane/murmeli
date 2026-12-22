#!/usr/bin/env bash
# Edit model test (#101, part 1 of #78, D-45): spoken instructions (shorter, more formal, fix the spelling,
# translate, an instruction in another language, a text holding a request, a new number, texts of growing length)
# carried out on invented texts by the built app (`Murmeli rewrite` with an "instruction"), with the real model,
# the time limit and the check. Reports counts, reasons, times and every result for reading; fails only when
# results are missing or a text past the model's context is not reported as such. Not part of Local CI: the
# feature is not built (D-30), and a baseline comes with it.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh) and the rewriting model; the first run downloads it (2.7 GB).
# MURMELI_REWRITE_MODEL=<file.gguf> uses another copy of the same file instead.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

edit() {
  if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
    "$BIN" rewrite --input "$1" --model "$MURMELI_REWRITE_MODEL" > "$2"
  else
    "$BIN" rewrite --input "$1" --download > "$2"
  fi
}

python3 -I scripts/model-test/edits.py build "$work/input.jsonl"
edit "$work/input.jsonl" "$work/output.jsonl"
python3 -I scripts/model-test/edits.py retry "$work/input.jsonl" "$work/output.jsonl" "$work/retry.jsonl"
if [ -s "$work/retry.jsonl" ]; then edit "$work/retry.jsonl" "$work/retried.jsonl"; else : > "$work/retried.jsonl"; fi
python3 -I scripts/model-test/edits.py report "$work/input.jsonl" "$work/output.jsonl" "$work/retried.jsonl"
