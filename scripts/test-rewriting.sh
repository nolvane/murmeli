#!/usr/bin/env bash
# End-to-end test of rewriting by app (#38, D-30): runs the model test's invented dictations (seven per
# language) in German, French, Italian and English through the built app (`Murmeli rewrite`) in every style,
# with the real model, the time limit and the check after rewriting, as a dictation does.
# It must not do worse than the recorded baseline (#57, D-32): per language and style, no fewer rewrites and
# no more results sent back by the check than in scripts/model-test/baseline.json. Every result that differs
# from the baseline is printed, for reading. `--record` writes a new baseline, only when nothing got worse.
# The same dictations also get a voice note's title (#85, D-42): per language, no fewer titles by the model
# (the rest keep their first words) than in the baseline.
# The developer style (#80, D-47) rewrites the dictations of developer.json and developer-holdout.json: no fewer
# of them may have all their expected terms in the pasted text than in the baseline, and none that had them all in
# the baseline may lose one (#122).
# `--style-file <file.json>` (#100, D-44) runs a candidate style of the model test instead (style text, examples and
# dictations in that file, plus every dictation of dictations.json) and only reports: it never reads or writes the
# baseline, and fails only when results are missing or a restored prompt state differs from a fresh one.
# `--dictations <file.json>` after it (#80) takes the dictations from that file instead of the style file's own,
# such as the held-out ones (`developer-holdout.json`). Every candidate dictation is scored: its expected terms
# must all be in the pasted text.
# Needs build/tools/Murmeli.app (TOOLS=1 scripts/build-app.sh) and the rewriting model; the first run downloads it
# (2.7 GB) into Murmeli's folder, as turning the feature on does. MURMELI_REWRITE_MODEL=<file.gguf> uses
# another copy of the same file instead.
set -euo pipefail

record=0
style_file=""
dictations_file=""
usage="usage: $0 [--record | --style-file <file.json> [--dictations <file.json>]]"
case "${1:-}" in
  "") ;;
  --record) record=1 ;;
  --style-file)
    style_file="${2:-}"; [ -f "$style_file" ] || { echo "no style file: $style_file" >&2; exit 2; }
    # Relative to where the script was called from, before the cd below.
    style_file="$(cd "$(dirname "$style_file")" && pwd)/$(basename "$style_file")"
    if [ "${3:-}" = --dictations ]; then
      dictations_file="${4:-}"; [ -f "$dictations_file" ] || { echo "no dictations file: $dictations_file" >&2; exit 2; }
      dictations_file="$(cd "$(dirname "$dictations_file")" && pwd)/$(basename "$dictations_file")"
    elif [ -n "${3:-}" ]; then
      echo "$usage" >&2; exit 2
    fi ;;
  *) echo "$usage" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
BIN="build/tools/Murmeli.app/Contents/MacOS/Murmeli"
BASELINE="scripts/model-test/baseline.json"
[ -x "$BIN" ] || { echo "Missing $BIN, run TOOLS=1 scripts/build-app.sh first" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [ -n "$dictations_file" ]; then
  # The style file's style and examples with the other file's dictations.
  python3 -I - "$style_file" "$dictations_file" "$work/style.json" <<'PY'
import json, sys
style = json.load(open(sys.argv[1]))
style["dictations"] = json.load(open(sys.argv[2]))["dictations"]
json.dump(style, open(sys.argv[3], "w"), ensure_ascii=False)
PY
  style_file="$work/style.json"
fi

rewrite() {
  local extra=()
  [ -n "$style_file" ] && extra=(--style-file "$style_file")
  if [ -n "${MURMELI_REWRITE_MODEL:-}" ]; then
    "$BIN" rewrite --input "$1" --model "$MURMELI_REWRITE_MODEL" ${extra[@]+"${extra[@]}"} > "$2"
  else
    "$BIN" rewrite --input "$1" --download ${extra[@]+"${extra[@]}"} > "$2"
  fi
}

if [ -n "$style_file" ]; then
  # Candidate mode (#100): every line without a style, so the candidate rewrites it.
  python3 -I - "$style_file" scripts/model-test/dictations.json "$work/input.jsonl" <<'PY'
import json, sys
candidate = json.load(open(sys.argv[1]))
existing = json.load(open(sys.argv[2]))["dictations"]
def line(key, item):
    return json.dumps({"id": key, "text": item["text"], "language": item["language"],
                       "swiss": item["language"] == "de"}, ensure_ascii=False) + "\n"
# The candidate's languages are those of its worked examples (#116: an English-only style).
languages = [l for l in ("de", "fr", "it", "en") if l in candidate["examples"]]
if not languages:
    sys.exit("The style file has no worked examples in German, French, Italian or English")
with open(sys.argv[3], "w") as out:
    for language in languages:
        own = [d for d in candidate["dictations"] if d["language"] == language]
        if len(own) < 2:
            sys.exit(f"The style file needs at least two dictations in {language}, it has {len(own)}")
        # Unscored: computes the candidate's longer fixed part once, outside a scored line's limit.
        out.write(line(f"warm-{language}", own[0]))
        for item in own:
            out.write(line(item["id"], item))
        for item in existing:
            if item["language"] == language:
                out.write(line(f'{item["id"]}-developer', item))
    # One per language again, after another language's fixed part: restored and fresh state must agree.
    for language in languages:
        item = [d for d in candidate["dictations"] if d["language"] == language][1]
        out.write(line(f'{item["id"]}-again', item))
PY
  rewrite "$work/input.jsonl" "$work/output.jsonl"
  python3 -I - "$work/input.jsonl" "$work/output.jsonl" "$work/retry.jsonl" <<'PY'
import json, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
timed_out = [out["id"] for out in map(json.loads, open(sys.argv[2]))
             if out["outcome"] == "timedOut" and not out["id"].startswith("warm-") and not out["id"].endswith("-again")]
with open(sys.argv[3], "w") as retry:
    for key in timed_out:
        language = inputs[key]["language"]
        retry.write(json.dumps(inputs[f"warm-{language}"], ensure_ascii=False) + "\n")
        retry.write(json.dumps(inputs[key], ensure_ascii=False) + "\n")
    if timed_out:
        print(f"Running {len(timed_out)} timed-out line(s) once more")
PY
  if [ -s "$work/retry.jsonl" ]; then rewrite "$work/retry.jsonl" "$work/retried.jsonl"; else : > "$work/retried.jsonl"; fi
  python3 -I - "$work/input.jsonl" "$work/output.jsonl" "$work/retried.jsonl" "$style_file" <<'PY'
import collections, json, re, statistics, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
everything = {out["id"]: out for out in map(json.loads, open(sys.argv[2]))}
for out in map(json.loads, open(sys.argv[3])):
    if not out["id"].startswith("warm-"):
        everything[out["id"]] = out
candidate = {d["id"]: d for d in json.load(open(sys.argv[4]))["dictations"]}
failures = []
if len(everything) != len(inputs):
    failures.append(f"{len(everything)} results for {len(inputs)} lines")
for key, again in everything.items():
    if key.endswith("-again"):
        first = everything.get(key.removesuffix("-again"), {})
        if "timedOut" in (first.get("outcome"), again["outcome"]):
            print(f"Not compared, timed out: {key}")
        elif (first.get("outcome"), first.get("result")) != (again["outcome"], again["result"]):
            failures.append(f"{key}: a restored state gave another result than a fresh one")
scored = [out for key, out in everything.items() if not key.startswith("warm-") and not key.endswith("-again")]
groups = (("candidate dictations", lambda k: k in candidate), ("existing dictations", lambda k: k.endswith("-developer")))
for group, keep in groups:
    rows = [out for out in scored if keep(out["id"])]
    print(f"\n{group}:")
    for language in ("de", "fr", "it", "en"):
        mine = [out for out in rows if inputs[out["id"]]["language"] == language]
        if not mine:
            continue
        outcomes = collections.Counter(out["outcome"] for out in mine)
        unchanged = sum(1 for out in mine
                        if out["outcome"] == "rewritten" and out["result"].strip() == inputs[out["id"]]["text"].strip())
        times = [out["ms"] for out in mine]
        # "check(MurmeliKit.RewriteCheck.Failure.numberChanged)" reads as "numberChanged".
        back = ", ".join(f"{re.sub(r'^check[(].*[.]|[)]$', '', k)} {v}" for k, v in sorted(outcomes.items()) if k != "rewritten")
        print(f"  {language}: {outcomes.get('rewritten', 0)} of {len(mine)} rewritten ({unchanged} unchanged), "
              + f"sent back: {back or 'none'}"
              + f"; median {statistics.median(times):.0f} ms, slowest {max(times)} ms")
markdown = [out["id"] for out in scored
            if out["outcome"] == "rewritten" and re.search(r"`|\*\*|^#|^- ", out["result"], re.M)]
sharp = [out["id"] for out in scored if inputs[out["id"]]["swiss"] and "ß" in out["result"]]
twice = [out["id"] for out in scored if out["outcome"] == "timedOut"]
print(f"\nBackticks or Markdown in pasted results: {len(markdown)} {markdown}")
print(f"ß in German results: {len(sharp)} {sharp}")
print(f"Timed out twice: {len(twice)} {twice}")
print("\nEvery result:")
for out in sorted(scored, key=lambda o: o["id"]):
    item = inputs[out["id"]]
    print(f'{out["id"]} [{out["outcome"]}, {out["ms"]} ms]\n  dictated {item["text"]}\n  pasted   {out["result"]}')
    if out.get("model"):
        print(f'  model    {out["model"]}')
    if out["id"] in candidate:
        print(f'  expect   {" | ".join(candidate[out["id"]]["expect"])}')
right = [out["id"] for out in scored if out["id"] in candidate
         and all(term in (out["result"] if out["outcome"] == "rewritten" else inputs[out["id"]]["text"])
                 for term in candidate[out["id"]]["expect"])]
missed = sorted(key for key in candidate if key not in right)
print(f"\nExpected terms in the pasted text: {len(right)} of {len(candidate)} "
      f"({100 * len(right) / max(1, len(candidate)):.0f} %); missed: {missed}")
for failure in failures:
    print("FAIL", failure)
sys.exit(1 if failures else 0)
PY
  exit $?
fi

python3 -I - scripts/model-test/dictations.json "$work/input.jsonl" scripts/model-test/developer.json \
  scripts/model-test/developer-holdout.json <<'PY'
import json, sys
dictations = json.load(open(sys.argv[1]))["dictations"]
developer = json.load(open(sys.argv[3]))["dictations"] + json.load(open(sys.argv[4]))["dictations"]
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
        for style in ("formal", "informal", "short", "precise"):
            for item in dictations:
                if item["language"] == language:
                    out.write(line(item, style))
    # Then four of them again, each after another fixed part, so computed afresh: the result must match.
    for language, style in (("de", "formal"), ("fr", "informal"), ("it", "short"), ("en", "formal"), ("fr", "precise")):
        item = [d for d in dictations if d["language"] == language][1]
        out.write(line(item, style, "-again"))
    # The developer style (#80) on its own dictations, grouped by language.
    for language in ("de", "fr", "it", "en"):
        for item in developer:
            if item["language"] == language:
                out.write(json.dumps({"id": f'{item["id"]}-developer', "text": item["text"], "language": language,
                                      "style": "developer", "swiss": language == "de"}, ensure_ascii=False) + "\n")
    # Voice note titles (#85), after every rewrite.
    for item in dictations:
        out.write(json.dumps({"id": f'{item["id"]}-title', "text": item["text"], "language": item["language"],
                              "task": "title", "swiss": item["language"] == "de"}, ensure_ascii=False) + "\n")
PY

rewrite "$work/input.jsonl" "$work/output.jsonl"

# A time limit depends on how busy the Mac is: lines that ran out of time run once more before they count.
python3 -I - "$work/input.jsonl" "$work/output.jsonl" "$work/retry.jsonl" <<'PY'
import json, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
timed_out = [out["id"] for out in map(json.loads, open(sys.argv[2]))
             if out["outcome"] == "timedOut" and out["id"] != "warm-up" and not out["id"].endswith("-again")]
with open(sys.argv[3], "w") as retry:
    if timed_out:
        retry.write(json.dumps(inputs["warm-up"], ensure_ascii=False) + "\n")
        for key in timed_out:
            retry.write(json.dumps(inputs[key], ensure_ascii=False) + "\n")
        print(f"Running {len(timed_out)} timed-out line(s) once more")
PY
if [ -s "$work/retry.jsonl" ]; then
  rewrite "$work/retry.jsonl" "$work/retried.jsonl"
else
  : > "$work/retried.jsonl"
fi

python3 -I - "$work/input.jsonl" "$work/output.jsonl" "$work/retried.jsonl" "$BASELINE" "$record" \
  scripts/model-test/developer.json scripts/model-test/developer-holdout.json <<'PY'
import collections, datetime, json, os, statistics, sys
inputs = {item["id"]: item for item in map(json.loads, open(sys.argv[1]))}
everything = {out["id"]: out for out in map(json.loads, open(sys.argv[2]))}
retried = {out["id"]: out for out in map(json.loads, open(sys.argv[3])) if out["id"] != "warm-up"}
baseline_path, record = sys.argv[4], sys.argv[5] == "1"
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
everything.update(retried)
titles = [out for key, out in everything.items() if key.endswith("-title")]
developer_outputs = [out for key, out in everything.items() if inputs[key].get("style") == "developer"]
outputs = [out for key, out in everything.items()
           if key != "warm-up" and not key.endswith("-again") and not key.endswith("-title")
           and inputs[key].get("style") != "developer"]

# The developer style (#80): every expected term in the pasted text (the dictation when it was sent back).
expected = {f'{d["id"]}-developer': d["expect"]
            for path in sys.argv[6:8] for d in json.load(open(path))["dictations"]}
developer_terms = 0
for out in developer_outputs:
    item = inputs[out["id"]]
    pasted = out["result"] if out["outcome"] == "rewritten" else item["text"]
    if all(term in pasted for term in expected[out["id"]]):
        developer_terms += 1
    if out["outcome"] != "rewritten" and out["result"] != item["text"]:
        failures.append(f'{out["id"]}: not rewritten ({out["outcome"]}) but the text changed')
    if item["swiss"] and "ß" in out["result"]:
        failures.append(f'{out["id"]}: ß with Swiss spelling')
    if out["outcome"] == "timedOut":
        failures.append(f'{out["id"]}: timed out twice')
if len(developer_outputs) != len(expected):
    failures.append(f"{len(developer_outputs)} developer results for {len(expected)} lines")

STYLES = ("formal", "informal", "short", "precise")
LANGUAGES = ("de", "fr", "it", "en")
counts = {language: {style: {"rewritten": 0, "sentBack": 0, "timedOut": 0} for style in STYLES}
          for language in LANGUAGES}
per_language = collections.Counter()
for out in outputs:
    item = inputs[out["id"]]
    cell = counts[item["language"]][item["style"]]
    if out["outcome"] == "rewritten":
        cell["rewritten"] += 1
        per_language[item["language"]] += 1
    elif out["outcome"] == "timedOut":
        cell["timedOut"] += 1
    else:
        cell["sentBack"] += 1
    if out["outcome"] != "rewritten" and out["result"] != item["text"]:
        failures.append(f'{out["id"]}: not rewritten ({out["outcome"]}) but the text changed')
    if item["swiss"] and "ß" in out["result"]:
        failures.append(f'{out["id"]}: ß with Swiss spelling')
# Most must come through whatever the baseline says: two thirds per language.
for language in LANGUAGES:
    total = sum(1 for out in outputs if inputs[out["id"]]["language"] == language)
    if per_language[language] * 3 < total * 2:
        failures.append(f"{language}: only {per_language[language]} of {total} rewritten")
    for style in STYLES:
        if counts[language][style]["timedOut"]:
            failures.append(f'{language} {style}: {counts[language][style]["timedOut"]} timed out twice')

# Titles (#85): titled by the model or the first words; a timeout counts as first words, as in a note.
title_counts = {language: 0 for language in LANGUAGES}
for out in titles:
    item = inputs[out["id"]]
    if out["outcome"] == "titled":
        title_counts[item["language"]] += 1
    elif out["outcome"] == "timedOut":
        # Ran once more already: a busy Mac, reported as such rather than as a worse model.
        failures.append(f'{out["id"]}: timed out twice')
    if item["swiss"] and "ß" in out["result"]:
        failures.append(f'{out["id"]}: ß with Swiss spelling')
    if not out["result"].strip():
        failures.append(f'{out["id"]}: empty title')
if len(titles) != sum(1 for key in inputs if key.endswith("-title")):
    failures.append(f"{len(titles)} titles for {sum(1 for key in inputs if key.endswith('-title'))} lines")

# Against the baseline: never fewer rewritten, never more sent back by the check, per language and style.
results = {out["id"]: {"outcome": out["outcome"], "result": out["result"]}
           for out in outputs + titles + developer_outputs}
baseline = json.load(open(baseline_path)) if os.path.exists(baseline_path) else None
worse = []
if baseline is None:
    worse.append(f"no baseline in {baseline_path}: record one with --record")
else:
    for language in LANGUAGES:
        for style in STYLES:
            now, then = counts[language][style], baseline["counts"].get(language, {}).get(style)
            if then is None:
                # A new style (precise, #116) gets its first counts with --record, like the first baseline.
                if not record:
                    worse.append(f"{language} {style}: not in the baseline, record it with --record")
                continue
            if now["rewritten"] < then["rewritten"]:
                worse.append(f'{language} {style}: {now["rewritten"]} rewritten, baseline {then["rewritten"]}')
            if now["sentBack"] > then["sentBack"]:
                worse.append(f'{language} {style}: {now["sentBack"]} sent back by the check, baseline {then["sentBack"]}')
    if "titleCounts" in baseline:
        for language in LANGUAGES:
            if title_counts[language] < baseline["titleCounts"].get(language, 0):
                worse.append(f'{language} titles: {title_counts[language]} by the model, baseline {baseline["titleCounts"].get(language, 0)}')
    elif not record:
        # The first title baseline is recorded like the first baseline: whatever passes the other checks.
        worse.append("no title counts in the baseline: record them with --record")
    if "developerTerms" in baseline:
        if developer_terms < baseline["developerTerms"]:
            worse.append(f'developer style: expected terms in {developer_terms} dictations, baseline {baseline["developerTerms"]}')
    elif not record:
        worse.append("no developer terms in the baseline: record them with --record")
    # Per dictation the baseline has (#122): new dictations raise the total, so a lost term fails on its own.
    kept, had_all = 0, 0
    for out in developer_outputs:
        old = baseline["results"].get(out["id"])
        if old is None:
            continue
        item = inputs[out["id"]]
        then = old["result"] if old["outcome"] == "rewritten" else item["text"]
        now = out["result"] if out["outcome"] == "rewritten" else item["text"]
        if all(term in then for term in expected[out["id"]]):
            had_all += 1
            if all(term in now for term in expected[out["id"]]):
                kept += 1
            else:
                worse.append(f'developer style: {out["id"]} lost an expected term it had in the baseline')
    print(f"Developer dictations of the baseline with all terms: {kept} of {had_all} still have them")
    changed = 0
    for key in sorted(results):
        old = baseline["results"].get(key)
        if old != results[key]:
            changed += 1
            before = f'{old["outcome"]}: {old["result"]}' if old else "not in the baseline"
            print(f"Changed {key}\n  before {before}\n  now    {results[key]['outcome']}: {results[key]['result']}")
            if everything[key].get("model"):
                print(f"  model  {everything[key]['model']}")
    print(f"{changed} of {len(results)} results differ from the baseline of {baseline.get('recorded', '?')}")

times = [out["ms"] for out in outputs]
print(f"Rewritten {sum(per_language.values())} of {len(outputs)} ({dict(per_language)}), "
      f"median {statistics.median(times):.0f} ms, slowest {max(times)} ms")
# Rewritten but word for word the dictation (the style not applied), and short results that changed without
# getting shorter, so both can be compared between runs (#58). Printed only; the pass rule stays D-32's.
unchanged = collections.Counter()
not_shorter = collections.Counter()
for out in outputs:
    item = inputs[out["id"]]
    if out["outcome"] != "rewritten":
        continue
    if out["result"].strip() == item["text"].strip():
        unchanged[item["language"], item["style"]] += 1
    elif item["style"] == "short" and len(out["result"]) >= len(item["text"]):
        not_shorter[item["language"]] += 1
for language in LANGUAGES:
    print(f"  {language}: " + ", ".join(f'{style} {counts[language][style]["rewritten"]} rewritten '
                                         f'({unchanged[language, style]} unchanged) '
                                         f'{counts[language][style]["sentBack"]} sent back' for style in STYLES)
          + f", {not_shorter[language]} short not shorter")
print(f"Titles by the model: {title_counts} of {len(titles)}")
print(f"Developer style: expected terms in {developer_terms} of {len(developer_outputs)} dictations")
print(f"Unchanged: " + ", ".join(f"{style} {sum(unchanged[l, style] for l in LANGUAGES)}" for style in STYLES)
      + f"; short changed but not shorter: {sum(not_shorter.values())}")

if record:
    # The first baseline is whatever passes the other checks; after that it may only get better.
    if failures or (worse and baseline is not None):
        for failure in failures + worse:
            print("FAIL", failure)
        print("Baseline not recorded: it may only get better.")
        sys.exit(1)
    for styles in counts.values():
        for cell in styles.values():
            del cell["timedOut"]
    with open(baseline_path, "w") as file:
        json.dump({"note": "Rewriting results of scripts/test-rewriting.sh that later runs must not fall below "
                           "(#57, D-32). Recorded with --record, only when nothing got worse.",
                   "recorded": datetime.date.today().isoformat(), "counts": counts, "titleCounts": title_counts,
                   "developerTerms": developer_terms, "results": results},
                  file, ensure_ascii=False, indent=2)
        file.write("\n")
    print(f"Baseline recorded in {baseline_path}")
    sys.exit(0)

for failure in failures + worse:
    print("FAIL", failure)
sys.exit(1 if failures or worse else 0)
PY
