#!/usr/bin/env bash
# End-to-end test of translation by app rule (#65, D-52): translates the model test's invented dictations
# (scripts/model-test/dictations.json) and the translation test's own (scripts/model-test/translation.json)
# from each of German, French, Italian and English into each of the other three, through the built app
# (`Murmeli translate`): the Apple Translation framework on this Mac, the time limit and the check, as a dictation
# does. Pairs not offered in the app yet are measured too.
# It must not do worse than the recorded baseline (scripts/model-test/translation-baseline.json): per language
# pair, no fewer translations pasted. Every result that differs from the baseline is printed, for reading.
# `--record` writes a new baseline, only when nothing got worse.
# Also checks that the app links the Translation framework weakly, so Murmeli still starts on macOS 14.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh), macOS 26 or later and the language pairs installed (System
# Settings → General → Language & Region → Translation Languages, or "Download…" in Settings → Languages).
set -euo pipefail

record=0
case "${1:-}" in
  "") ;;
  --record) record=1 ;;
  *) echo "usage: $0 [--record]" >&2; exit 2 ;;
esac

cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
BASELINE="scripts/model-test/translation-baseline.json"
[ -x "$BIN" ] || { echo "missing $BIN: run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

if ! otool -l "$BIN" | grep -B3 "Translation.framework" | grep -q LC_LOAD_WEAK_DYLIB; then
  echo "FAIL the app links Translation.framework strongly; it would not start on macOS before 14.4" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT

python3 -I - "$work/input.jsonl" <<'PY'
import json, sys
dictations = json.load(open("scripts/model-test/dictations.json"))["dictations"]
dictations += json.load(open("scripts/model-test/translation.json"))["dictations"]
languages = ["de", "fr", "it", "en"]
with open(sys.argv[1], "w") as out:
    for item in dictations:
        for target in languages:
            if target == item["language"]:
                continue
            out.write(json.dumps({"id": f"{item['id']}>{target}", "text": item["text"], "language": item["language"],
                                  "target": target, "swiss": target == "de"}, ensure_ascii=False) + "\n")
PY

"$BIN" translate --input "$work/input.jsonl" > "$work/output.jsonl"

python3 -I - "$work/output.jsonl" "$BASELINE" "$record" <<'PY'
import collections, json, os, sys
output, baseline_path, record = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
rows = [json.loads(line) for line in open(output)]
if not rows:
    sys.exit("FAIL no results")
baseline = json.load(open(baseline_path)) if os.path.exists(baseline_path) else {"pairs": {}, "results": {}}

pairs = collections.defaultdict(lambda: [0, 0])
results = {}
for row in rows:
    pair = f"{row['language']}>{row['target']}"
    pairs[pair][1] += 1
    if row["outcome"] == "translated":
        pairs[pair][0] += 1
    results[row["id"]] = {"outcome": row["outcome"], "result": row["result"]}

worse = [pair for pair in baseline["pairs"] if pair not in pairs]
for pair in sorted(pairs):
    done, total = pairs[pair]
    before = baseline["pairs"].get(pair)
    note = "" if before is None else f" (baseline {before})"
    print(f"{pair}: {done} of {total} translated{note}")
    if before is not None and done < before:
        worse.append(pair)

for key in sorted(results):
    old = baseline["results"].get(key)
    new = results[key]
    if old is None or old != new:
        print(f"\nchanged {key}: {old['outcome'] if old else 'new'} -> {new['outcome']}\n  {new['result']}")

ms = sorted(row["ms"] for row in rows)
print(f"\nmedian {ms[len(ms) // 2]} ms, slowest {ms[-1]} ms")

if worse:
    sys.exit("FAIL fewer translations than the baseline (or none) for: " + ", ".join(sorted(worse)))
if record:
    with open(baseline_path, "w") as f:
        json.dump({"pairs": {p: pairs[p][0] for p in sorted(pairs)}, "results": results}, f, ensure_ascii=False,
                  indent=1, sort_keys=True)
        f.write("\n")
    print(f"recorded {baseline_path}")
print("translation test passed")
PY
