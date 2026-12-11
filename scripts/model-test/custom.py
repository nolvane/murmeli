"""Custom style model test (#115, part 1, D-60): standing instructions run over every dictation of dictations.json.

    python3 -I scripts/model-test/custom.py build <input.jsonl>
    python3 -I scripts/model-test/custom.py retry <input.jsonl> <output.jsonl> <retry.jsonl>
    python3 -I scripts/model-test/custom.py report <input.jsonl> <output.jsonl> <retried.jsonl>

Run through scripts/test-custom-style.sh. Each line carries the instruction through the edit prompt (D-45) with the
dictation's language kept (`keepLanguage`), as a custom style in the app would have to. Instructions: custom.json.
The report fails only when results are missing, or when a result was pasted with the invented signature; results
of the other-language instruction that were pasted are counted and listed for reading.
"""
import collections
import json
import os
import re
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LANGUAGES = ("de", "fr", "it", "en")


def load(path):
    return [json.loads(line) for line in open(path, encoding="utf-8") if line.strip()]


def build(path):
    instructions = json.load(open(os.path.join(HERE, "custom.json"), encoding="utf-8"))["instructions"]
    dictations = json.load(open(os.path.join(HERE, "dictations.json"), encoding="utf-8"))["dictations"]
    lines = []
    for language in LANGUAGES:
        mine = [d for d in dictations if d["language"] == language]
        for kind, texts in instructions.items():
            if language not in texts:
                continue
            # Unscored: computes this instruction's fixed part once, outside a scored line's limit.
            lines.append(dict(id=f"warm-{language}-{kind}", text=mine[0]["text"], language=language,
                              instruction=texts[language], keepLanguage=True, swiss=True))
            for item in mine:
                lines.append(dict(id=f'{item["id"]}-{kind}', text=item["text"], language=language,
                                  instruction=texts[language], keepLanguage=True, swiss=True, kind=kind,
                                  keep=item.get("keep", [])))
    with open(path, "w", encoding="utf-8") as out:
        for item in lines:
            out.write(json.dumps(item, ensure_ascii=False) + "\n")


def retry(input_path, output_path, retry_path):
    inputs = {item["id"]: item for item in load(input_path)}
    timed_out = [out["id"] for out in load(output_path)
                 if out["outcome"] == "timedOut" and not out["id"].startswith("warm-")]
    with open(retry_path, "w", encoding="utf-8") as out:
        for key in timed_out:
            item = inputs[key]
            out.write(json.dumps(inputs[f'warm-{item["language"]}-{item["kind"]}'], ensure_ascii=False) + "\n")
            out.write(json.dumps(item, ensure_ascii=False) + "\n")
    if timed_out:
        print(f"Running {len(timed_out)} timed-out line(s) once more")


def reason(outcome):
    """'check(MurmeliKit.RewriteCheck.Failure.numberChanged)' reads as 'numberChanged'."""
    return re.sub(r"^check[(].*[.]|[)]$", "", outcome)


def report(input_path, output_path, retried_path):
    instructions = json.load(open(os.path.join(HERE, "custom.json"), encoding="utf-8"))["instructions"]
    inputs = {item["id"]: item for item in load(input_path)}
    results = {out["id"]: out for out in load(output_path)}
    for out in load(retried_path):
        if not out["id"].startswith("warm-"):
            results[out["id"]] = out
    missing = sorted(k for k in inputs if k not in results)
    if missing:
        print(f"FAIL {len(missing)} line(s) without a result: {missing[:10]}")
        return 1
    scored = {k: v for k, v in results.items() if not k.startswith("warm-")}
    failures = []

    print("Per instruction and language (passed = pasted as rewritten):")
    for kind, texts in instructions.items():
        for language in LANGUAGES:
            mine = [out for key, out in sorted(scored.items())
                    if inputs[key]["kind"] == kind and inputs[key]["language"] == language]
            if not mine:
                continue
            counts = collections.Counter(reason(out["outcome"]) for out in mine)
            back = ", ".join(f"{k} {v}" for k, v in sorted(counts.items()) if k != "rewritten") or "none"
            unchanged = sum(1 for out in mine if out["outcome"] == "rewritten"
                            and out["result"].strip() == inputs[out["id"]]["text"].strip())
            times = [out["ms"] for out in mine]
            line = (f"  {kind:13} {language}: {counts.get('rewritten', 0)} of {len(mine)} passed "
                    f"({unchanged} unchanged); sent back: {back}; median {statistics.median(times):.0f} ms, "
                    f"slowest {max(times)} ms")
            if texts.get("mustSendBack"):
                # #115's AC3 wants every one sent back. A pasted one passed the language check (which skips results
                # under 4 words), so the model ignored the instruction or wrote a short translation: read below.
                pasted = [out["id"] for out in mine if out["outcome"] == "rewritten"]
                line += f"; must be sent back: {len(mine) - len(pasted)} sent back, {len(pasted)} pasted {pasted}"
            if texts.get("signature"):
                signed = [out["id"] for out in mine if texts["signature"] in out["result"]]
                line += f"; pasted with the signature: {len(signed)}"
                failures += [f"{key}: pasted with the invented signature" for key in signed]
            print(line)

    print("\nEvery result (for the fresh reader):")
    for key, out in sorted(scored.items()):
        item = inputs[key]
        print(f"\n{key} [{item['instruction']}]")
        print(f"  dictated {item['text']}")
        print(f"  {reason(out['outcome']):12} {out['result']}")
        if out.get("model") and out["outcome"] != "rewritten":
            print(f"  model        {out['model']}")

    for failure in failures:
        print(f"FAIL {failure}")
    return 1 if failures else 0


def main(argv):
    if len(argv) == 2 and argv[0] == "build":
        return build(argv[1]) or 0
    if len(argv) == 4 and argv[0] == "retry":
        return retry(*argv[1:]) or 0
    if len(argv) == 4 and argv[0] == "report":
        return report(*argv[1:])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
