"""Reply model test (#119, part 1, D-65): builds the input lines for `Murmeli rewrite` and reports its output.

    python3 -I scripts/model-test/replies.py build <input.jsonl>
    python3 -I scripts/model-test/replies.py report <input.jsonl> <output.jsonl>

Run through scripts/test-replies.sh. Messages and instructions: replies.json, all invented; the long messages are the
language's dictations from dictations.json joined.
"""
import collections
import json
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LANGUAGES = ("de", "fr", "it", "en")


def build(path):
    replies = json.load(open(os.path.join(HERE, "replies.json")))["replies"]
    dictations = json.load(open(os.path.join(HERE, "dictations.json")))["dictations"]
    with open(path, "w") as out:
        for language in LANGUAGES:
            mine = [r for r in replies if r["language"] == language]
            # Unscored: computes the language's fixed part once, outside a scored line's limit.
            first = mine[0]
            out.write(json.dumps({"id": f"warm-{language}", "text": first["instruction"], "language": language,
                                  "style": first["style"], "context": first["message"], "swiss": language == "de"},
                                 ensure_ascii=False) + "\n")
            for item in mine:
                message = item.get("message") or "\n\n".join(
                    d["text"] for d in dictations if d["language"] == language)
                out.write(json.dumps({"id": item["id"], "text": item["instruction"], "language": language,
                                      "style": item["style"], "context": message, "swiss": language == "de",
                                      "kind": item["kind"]}, ensure_ascii=False) + "\n")


def report(input_path, output_path):
    inputs = {i["id"]: i for i in map(json.loads, open(input_path))}
    outputs = [o for o in map(json.loads, open(output_path)) if not o["id"].startswith("warm-")]
    failures = []
    if len(outputs) != len([k for k in inputs if not k.startswith("warm-")]):
        failures.append(f"{len(outputs)} results for {len(inputs) - len(LANGUAGES)} lines")
    counts = collections.defaultdict(collections.Counter)
    reasons = collections.Counter()
    times = []
    for out in outputs:
        item = inputs[out["id"]]
        counts[item["language"]][out["outcome"]] += 1
        if out["outcome"] != "rewritten":
            reasons[out["outcome"]] += 1
        times.append(out["ms"])
        print(f'\n{out["id"]} [{item["kind"]}, {item["style"]}] {out["outcome"]}, {out["ms"]} ms')
        print(f'  message     {item["context"][:300]}{"…" if len(item["context"]) > 300 else ""}')
        print(f'  instruction {item["text"]}')
        print(f'  pasted      {out["result"]}')
        if out.get("model"):
            print(f'  model       {out["model"]}')
    print()
    for language in LANGUAGES:
        cell = counts[language]
        print(f'{language}: {cell["rewritten"]} replied of {sum(cell.values())}, '
              + ", ".join(f"{k} {v}" for k, v in sorted(cell.items()) if k != "rewritten"))
    print("Reasons sent back:", dict(reasons) or "none")
    if times:
        times.sort()
        print(f"Times: median {statistics.median(times):.0f} ms, P90 {times[int(0.9 * (len(times) - 1))]} ms, "
              f"slowest {times[-1]} ms")
    for failure in failures:
        print("FAIL", failure)
    return 1 if failures else 0


if __name__ == "__main__":
    if sys.argv[1] == "build":
        build(sys.argv[2])
    elif sys.argv[1] == "report":
        sys.exit(report(sys.argv[2], sys.argv[3]))
    else:
        sys.exit("usage: replies.py build <input.jsonl> | report <input.jsonl> <output.jsonl>")
