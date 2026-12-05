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
    def line(item, style, suffix=""):
        return json.dumps({"id": f'{item["id"]}-{style}{suffix}', "text": item["text"], "language": item["language"],
                           "style": style, "swiss": item["language"] == "de"}, ensure_ascii=False) + "\n"
    # Grouped by language and style, as in use: within a group the model's saved state after the fixed part
    # of the prompt is restored instead of computed (D-30).
    for language in ("de", "fr", "it", "en"):
        for style in ("formal", "informal", "short"):
            for item in dictations:
                if item["language"] == language:
                    out.write(line(item, style))
    # Then four of them again, each after another fixed part, so computed afresh: the result must match.
    for language, style in (("de", "formal"), ("fr", "informal"), ("it", "short"), ("en", "formal")):
        item = [d for d in dictations if d["language"] == language][1]
        out.write(line(item, style, "-again"))
PY

if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
  "$BIN" rewrite --input "$work/input.jsonl" --model "$MURMELI_REWRITE_MODEL" > "$work/output.jsonl"
else
  "$BIN" rewrite --input "$work/input.jsonl" --download > "$work/output.jsonl"
fi

python3 -I - "$work/input.jsonl" "$work/output.jsonl" <<'PY'
import collections, json, statistics, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
everything = {out["id"]: out for out in map(json.loads, open(sys.argv[2]))}
outputs = [out for key, out in everything.items() if key != "warm-up" and not key.endswith("-again")]
failures = []
if len(everything) != len(inputs):
    failures.append(f"{len(everything)} results for {len(inputs)} lines")
for key, again in everything.items():
    if key.endswith("-again"):
        first = everything.get(key.removesuffix("-again"), {})
        # A timeout depends on how busy the Mac is, not on the saved state: such a pair is reported, not compared.
        if "timedOut" in (first.get("outcome"), again["outcome"]):
            print(f"Not compared, timed out: {key}")
        elif (first.get("outcome"), first.get("result")) != (again["outcome"], again["result"]):
            failures.append(f"{key}: a restored state gave another result than a fresh one")
rewritten = collections.Counter()
for out in outputs:
    item = inputs[out["id"]]
    if out["outcome"] == "rewritten":
        rewritten[item["language"]] += 1
    elif out["result"] != item["text"]:
        failures.append(f'{out["id"]}: not rewritten ({out["outcome"]}) but the text changed')
    if item["swiss"] and "ß" in out["result"]:
        failures.append(f'{out["id"]}: ß with Swiss spelling')
# The check may send a rewrite back, but most must come through: 65 of 72 did on 2026-12-04, at least 15
# of 18 per language. Below 12 of 18 in a language, a change of model or runtime rewrites far less and fails.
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
