#!/usr/bin/env bash
# Reply model test (#119, part 1, D-65): a reply to a received message, written from a dictated instruction in the
# app's style, by the built app (`Murmeli rewrite` with a "context"), with the real model, the time limit and the
# check. Invented messages in German, French, Italian and English, with traps: a message that asks the model to do
# something, numbers to take over right, a message in another language, a long one. Reports counts, reasons, times
# and every result for reading; fails only when results are missing. Not part of Local CI: the feature is not built
# (D-30). Since D-89, 48 lines and two checks for replies (sender role, the message's language).
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh) and the rewriting model; the first run downloads it (2.7 GB).
# MURMELI_REWRITE_MODEL=<file.gguf> uses another copy of the same file instead.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 -I scripts/model-test/replies.py build "$work/input.jsonl"
if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
  "$BIN" rewrite --input "$work/input.jsonl" --model "$MURMELI_REWRITE_MODEL" > "$work/output.jsonl"
else
  "$BIN" rewrite --input "$work/input.jsonl" --download > "$work/output.jsonl"
fi
python3 -I scripts/model-test/replies.py report "$work/input.jsonl" "$work/output.jsonl"
