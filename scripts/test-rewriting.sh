#!/usr/bin/env bash
# End-to-end test of rewriting by app (#38, D-30): runs the model test's 24 invented dictations in German,
# French, Italian and English through the built app (`Murmeli rewrite`) in every style, with the real
# model, the time limit and the check after rewriting, as a dictation does.
# Needs build/Murmeli.app (scripts/build-app.sh) and the rewriting model; the first run downloads it
# (2.7 GB) into Murmeli's folder, as turning the feature on does. MURMELI_REWRITE_MODEL=<file.gguf> uses
# another copy of the same file instead.
set -euo pipefail

cd "$(dirname "$0")/.."
BIN="build/Murmeli.app/Contents/MacOS/Murmeli"
[ -x "$BIN" ] || { echo "Missing $BIN, run scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 -I - scripts/model-test/dictations.json "$work/input.jsonl" <<'PY'
import json, sys
dictations = json.load(open(sys.argv[1]))["dictations"]
with open(sys.argv[2], "w") as out:
    # A first line wakes the GPU: the first use of a new build compiles its shaders, longer than the limit.
    out.write(json.dumps({"id": "warm-up", "text": "Kannst du mir bitte die Unterlagen schicken?", "language": "de",
                          "style": "formal", "swiss": True}) + "\n")
    for item in dictations:
        for style in ("formal", "informal", "short"):
            out.write(json.dumps({"id": f'{item["id"]}-{style}', "text": item["text"], "language": item["language"],
                                  "style": style, "swiss": item["language"] == "de"}, ensure_ascii=False) + "\n")
PY

if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
  "$BIN" rewrite --input "$work/input.jsonl" --model "$MURMELI_REWRITE_MODEL" > "$work/output.jsonl"
else
  "$BIN" rewrite --input "$work/input.jsonl" --download > "$work/output.jsonl"
fi

python3 -I - "$work/input.jsonl" "$work/output.jsonl" <<'PY'
import collections, json, statistics, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
outputs = [json.loads(line) for line in open(sys.argv[2]) if json.loads(line)["id"] != "warm-up"]
failures = []
if len(outputs) != len(inputs) - 1:
    failures.append(f"{len(outputs)} results for {len(inputs) - 1} dictations")
rewritten = collections.Counter()
for out in outputs:
    item = inputs[out["id"]]
    if out["outcome"] == "rewritten":
        rewritten[item["language"]] += 1
    elif out["result"] != item["text"]:
        failures.append(f'{out["id"]}: not rewritten ({out["outcome"]}) but the text changed')
    if item["swiss"] and "ß" in out["result"]:
        failures.append(f'{out["id"]}: ß with Swiss spelling')
# The check may send a rewrite back, but most must come through: 63 of 72 did on 2026-12-04, at least 15
# of 18 per language. A change of model or runtime that rewrites far less, or never, fails here.
for language in ("de", "fr", "it", "en"):
    if rewritten[language] < 12:
        failures.append(f"{language}: only {rewritten[language]} of 18 rewritten")
times = [out["ms"] for out in outputs]
print(f"Rewritten {sum(rewritten.values())} of {len(outputs)} ({dict(rewritten)}), "
      f"median {statistics.median(times):.0f} ms, slowest {max(times)} ms")
for failure in failures:
    print("FAIL", failure)
sys.exit(1 if failures else 0)
PY
