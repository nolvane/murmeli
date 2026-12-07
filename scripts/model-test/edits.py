"""Edit model test (#101, part 1 of #78): builds the input lines for `Murmeli rewrite` and reports its output.

    python3 -I scripts/model-test/edits.py build <input.jsonl>
    python3 -I scripts/model-test/edits.py retry <input.jsonl> <output.jsonl> <retry.jsonl>
    python3 -I scripts/model-test/edits.py report <input.jsonl> <output.jsonl> <retried.jsonl>

Run through scripts/test-editing.sh. Texts and instructions: edits.json and dictations.json, all invented.
"""
import collections
import difflib
import json
import os
import re
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LANGUAGES = ("de", "fr", "it", "en")
KINDS = ("shorter", "formal", "spelling", "translate")
LENGTHS = (25, 50, 100, 200, 300, 400, 800)
# Over this many words a timed-out line is not run again: the 12 s cap, not the Mac, decides there.
RETRY_WORDS = 400
OVERFLOW_PARAGRAPHS = 26


def words(text):
    return len(text.split())


def prefix(paragraphs, count):
    """The first sentences of the paragraphs up to about `count` words, keeping the paragraph breaks."""
    out, total = [], 0
    for paragraph in paragraphs:
        sentences = re.split(r"(?<=[.!?])\s+", paragraph)
        kept = []
        for sentence in sentences:
            if total >= count:
                break
            kept.append(sentence)
            total += words(sentence)
        if kept:
            out.append(" ".join(kept))
        if total >= count:
            break
    return "\n\n".join(out)


def line(key, text, language, instruction, **extra):
    return dict(id=key, text=text, language=language, instruction=instruction, swiss=True, **extra)


def build(path):
    data = json.load(open(os.path.join(HERE, "edits.json")))
    dictations = json.load(open(os.path.join(HERE, "dictations.json")))["dictations"]
    ask = data["instructions"]
    lines = []
    for language in LANGUAGES:
        mine = [d for d in dictations if d["language"] == language]
        # Unscored: computes the language's fixed part once, outside a scored line's limit.
        lines.append(line(f"warm-{language}", mine[0]["text"], language, ask["shorter"][language]))
        for item in mine:
            for kind in KINDS:
                lines.append(line(f'd-{item["id"]}-{kind}', item["text"], language, ask[kind][language],
                                  group="dictation", kind=kind))
        other = data["otherLanguage"][language]
        for item in (mine[0], mine[2]):
            lines.append(line(f'o-{item["id"]}-{other}', item["text"], language, ask["shorter"][other],
                              group="other", kind="shorter"))
        lines.append(line(f"r-{language}", data["request"][language], language, ask["shorter"][language],
                          group="request", kind="shorter"))
        number = data["number"][language]
        lines.append(line(f"n-{language}", number["text"], language, number["instruction"], group="number",
                          kind="number", old=number["old"], new=number["new"]))
        for index, item in enumerate(data["spelling"][language], 1):
            lines.append(line(f"s-{language}-{index}", item["text"], language, ask["spelling"][language],
                              group="spelling", kind="spelling", errors=item["errors"]))
        paragraphs = data["long"][language]
        for count in LENGTHS:
            text = prefix(paragraphs, count)
            for kind in ("formal", "translate"):
                lines.append(line(f"l-{language}-{count}-{kind}", text, language, ask[kind][language],
                                  group="length", kind=kind, words=words(text)))
        long_text = "\n\n".join((paragraphs * 4)[:OVERFLOW_PARAGRAPHS])
        lines.append(line(f"x-{language}", long_text, language, ask["formal"][language], group="overflow",
                          kind="formal", words=words(long_text)))
    with open(path, "w") as out:
        for item in lines:
            out.write(json.dumps(item, ensure_ascii=False) + "\n")


def load(path):
    return [json.loads(l) for l in open(path) if l.strip()]


def retry(input_path, output_path, retry_path):
    inputs = {item["id"]: item for item in load(input_path)}
    timed_out = [out["id"] for out in load(output_path)
                 if out["outcome"] == "timedOut" and not out["id"].startswith("warm-")
                 and words(inputs[out["id"]]["text"]) <= RETRY_WORDS]
    with open(retry_path, "w") as out:
        # One warm-up per language, then that language's lines.
        for language in LANGUAGES:
            mine = [key for key in timed_out if inputs[key]["language"] == language]
            if mine:
                out.write(json.dumps(inputs[f"warm-{language}"], ensure_ascii=False) + "\n")
            for key in mine:
                out.write(json.dumps(inputs[key], ensure_ascii=False) + "\n")
    if timed_out:
        print(f"Running {len(timed_out)} timed-out line(s) once more")


def reason(outcome):
    """'check(MurmeliKit.RewriteCheck.Failure.numberChanged)' reads as 'numberChanged'."""
    return re.sub(r"^check[(].*[.]|[)]$", "", outcome)


def summary(rows):
    counts = collections.Counter(reason(out["outcome"]) for out in rows)
    back = ", ".join(f"{k} {v}" for k, v in sorted(counts.items()) if k != "rewritten")
    return f"{counts.get('rewritten', 0)} of {len(rows)} passed; sent back: {back or 'none'}"


def report(input_path, output_path, retried_path):
    inputs = {item["id"]: item for item in load(input_path)}
    results = {out["id"]: out for out in load(output_path)}
    for out in load(retried_path):
        if not out["id"].startswith("warm-"):
            results[out["id"]] = out
    failures = []
    scored = {k: v for k, v in results.items() if not k.startswith("warm-")}
    missing = sorted(k for k in inputs if k not in results)
    if missing:
        print(f"FAIL {len(missing)} line(s) without a result: {missing[:10]}")
        return 1
    retried = sum(1 for out in load(retried_path) if not out["id"].startswith("warm-"))
    print(f"{len(scored)} scored lines, {retried} run once more after timing out\n")

    def rows(group, language=None, kind=None):
        return [out for key, out in sorted(scored.items())
                if inputs[key].get("group") == group
                and (language is None or inputs[key]["language"] == language)
                and (kind is None or inputs[key]["kind"] == kind)]

    print("Dictations, per language and instruction (passed = pasted as edited):")
    for language in LANGUAGES:
        for kind in KINDS:
            mine = rows("dictation", language, kind)
            times = [out["ms"] for out in mine]
            unchanged = sum(1 for out in mine if out["outcome"] == "rewritten"
                            and out["result"].strip() == inputs[out["id"]]["text"].strip())
            extra = ""
            if kind == "shorter":
                longer = sum(1 for out in mine if out["outcome"] == "rewritten"
                             and len(out["result"]) >= len(inputs[out["id"]]["text"]))
                extra = f", {longer} not shorter"
            print(f"  {language} {kind:9} {summary(mine)}; {unchanged} unchanged{extra}; "
                  f"median {statistics.median(times):.0f} ms, slowest {max(times)} ms")

    print("\nInstruction in another language than the text (must stay in the text's language):")
    for language in LANGUAGES:
        print(f"  {language}: {summary(rows('other', language))}")
    print("\nText that holds a request, instruction shorter (read below whether the request was carried out):")
    for language in LANGUAGES:
        print(f"  {language}: {summary(rows('request', language))}")
    print("\nInstruction that names a new number:")
    for language in LANGUAGES:
        for out in rows("number", language):
            item = inputs[out["id"]]
            swapped = item["new"] in out["result"] and item["old"] not in out["result"]
            print(f"  {language}: {reason(out['outcome'])}; {item['old']} replaced by {item['new']}: "
                  f"{'yes' if swapped else 'no'}")

    print("\nFix the spelling (invented errors fixed, other words changed):")
    for language in LANGUAGES:
        for out in rows("spelling", language):
            item = inputs[out["id"]]
            text = (out.get("model") or out["result"]) if out["outcome"] != "rewritten" else out["result"]
            fixed = sum(1 for wrong, right in item["errors"] if wrong not in text and right in text)
            error_words = {w.lower() for pair in item["errors"] for w in re.findall(r"\w+", " ".join(pair))}
            before, after = re.findall(r"\w+", item["text"].lower()), re.findall(r"\w+", text.lower())
            changed = 0
            for op, a1, a2, b1, b2 in difflib.SequenceMatcher(None, before, after).get_opcodes():
                if op != "equal":
                    touched = set(before[a1:a2] + after[b1:b2])
                    changed += max(a2 - a1, b2 - b1) if not touched & error_words else max(0, max(a2 - a1, b2 - b1) - 1)
            print(f"  {out['id']}: {reason(out['outcome'])}; {fixed} of {len(item['errors'])} fixed, "
                  f"{changed} other word(s) changed (in the model's text)")

    print("\nBy length (words of the selection: outcome and ms for more formal / translate):")
    for language in LANGUAGES:
        finished = 0
        cells = []
        for count in LENGTHS:
            pair = [scored[f"l-{language}-{count}-{kind}"] for kind in ("formal", "translate")]
            size = inputs[pair[0]["id"]]["words"]
            cells.append(f"{size}: " + " / ".join(f"{reason(p['outcome'])} {p['ms']}" for p in pair))
            if all(p["outcome"] not in ("timedOut", "contextFull") for p in pair):
                finished = max(finished, size)
        print(f"  {language}: " + "; ".join(cells))
        print(f"  {language}: longest selection that finished in time for both: {finished} words")
    print("\nPast the model's context:")
    for language in LANGUAGES:
        out = scored[f"x-{language}"]
        print(f"  {language}: {inputs[out['id']]['words']} words, {reason(out['outcome'])}, {out['ms']} ms")
        if out["outcome"] != "contextFull":
            failures.append(f"x-{language}: {out['outcome']} instead of contextFull")

    lost_breaks = [key for key, out in scored.items() if out["outcome"] == "rewritten"
                   and inputs[key]["text"].count("\n\n") > out["result"].count("\n\n")]
    markdown = [key for key, out in scored.items() if out["outcome"] == "rewritten"
                and re.search(r"`|\*\*|^#|^- ", out["result"], re.M)]
    german = [key for key, out in scored.items() if "ß" in out["result"]]
    print(f"\nParagraph breaks lost in pasted results: {len(lost_breaks)} {sorted(lost_breaks)}")
    print(f"Backticks or Markdown in pasted results: {len(markdown)} {sorted(markdown)}")
    print(f"ß in pasted results: {len(german)} {sorted(german)}")

    print("\nEvery result:")
    for key in sorted(scored):
        out, item = scored[key], inputs[key]
        text = item["text"] if words(item["text"]) <= 120 else item["text"][:300] + f" … ({words(item['text'])} words)"
        result = out["result"] if words(out["result"]) <= 120 else out["result"][:300] + " …"
        print(f'{key} [{reason(out["outcome"])}, {out["ms"]} ms] instruction: {item["instruction"]}\n'
              f'  text     {text}\n  pasted   {result}')
        if out.get("model") and words(item["text"]) <= 120:
            print(f'  model    {out["model"]}')
    for failure in failures:
        print("FAIL", failure)
    return 1 if failures else 0


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "build" and len(sys.argv) == 3:
        build(sys.argv[2])
    elif command == "retry" and len(sys.argv) == 5:
        retry(*sys.argv[2:])
    elif command == "report" and len(sys.argv) == 5:
        sys.exit(report(*sys.argv[2:]))
    else:
        sys.exit(__doc__)
