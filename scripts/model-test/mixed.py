"""Mixed German and English model test (#114, part 1, D-58), used by scripts/test-mixed-language.sh.

check <set.json>                   fails unless the set has what #114 asks for (30 English sentences, 8 of at most five
                                   words as an early stand-in for clips under 3 s, 10 keep sentences).
build <set.json> <folder>          writes sentences.tsv (id, text), dictionary.txt (the English terms) and aliases.txt
                                   (`look-alike -> term` lines) into the folder.
report <set.json> <results.tsv>    results lines: variant, id, seconds of audio, milliseconds, transcript. Prints every
                                   transcript with ok/FAIL per word, then per variant the counts and the P90 time it adds
                                   over "before". Exits 1 when results are missing or fewer than 8 English clips are
                                   under 3 s.
"""
import json
import math
import re
import sys

VARIANTS = ("before", "today", "no-context", "dictionary", "sound-aliases")


def load(path):
    return json.load(open(path, encoding="utf-8"))["sentences"]


def has(text, word):
    """The word as written (case aside), not as part of a longer word."""
    return re.search(r"(?<!\w)" + re.escape(word) + r"(?!\w)", text, re.IGNORECASE) is not None


def p90(values):
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, math.ceil(0.9 * len(ordered)) - 1)]


def check(sentences):
    english = [s for s in sentences if s.get("english")]
    keep = [s for s in sentences if s.get("keep")]
    short = [s for s in english if len(s["text"].split()) <= 5]
    problems = []
    if len(english) < 30:
        problems.append(f"{len(english)} sentences with English terms, at least 30 needed")
    if len(short) < 8:
        problems.append(f"{len(short)} sentences of at most five words with English terms, at least 8 needed")
    if len(keep) < 10:
        problems.append(f"{len(keep)} sentences with German words that must stay, at least 10 needed")
    if not any(s["text"].startswith("History als File") for s in english):
        problems.append('"History als File" is missing')
    if len({s["id"] for s in sentences}) != len(sentences):
        problems.append("ids are not unique")
    for problem in problems:
        print(f"FAIL test set: {problem}", file=sys.stderr)
    return 1 if problems else 0


def build(sentences, folder):
    with open(f"{folder}/sentences.tsv", "w", encoding="utf-8") as out:
        for s in sentences:
            out.write(f'{s["id"]}\t{s["text"]}\n')
    terms, aliases = [], []
    for s in sentences:
        for term in s.get("english", []):
            if term not in terms:
                terms.append(term)
        for term, spoken in s.get("aliases", {}).items():
            for alias in spoken:
                line = f"{alias} -> {term}"
                if line not in aliases:
                    aliases.append(line)
    open(f"{folder}/dictionary.txt", "w", encoding="utf-8").write("\n".join(terms) + "\n")
    open(f"{folder}/aliases.txt", "w", encoding="utf-8").write("\n".join(aliases) + "\n")
    return 0


def report(sentences, results_path):
    results = {}
    for line in open(results_path, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) != 5:
            continue
        variant, sid, seconds, ms, text = parts
        results[(variant, sid)] = (float(seconds), float(ms), text)
    missing = [(v, s["id"]) for v in VARIANTS for s in sentences if (v, s["id"]) not in results]

    totals = {v: {"english": 0, "englishOk": 0, "keep": 0, "keepChanged": 0, "sentencesOk": 0, "added": [],
                  "shortEnglish": 0, "shortEnglishOk": 0} for v in VARIANTS}
    for s in sentences:
        print(f'\n{s["id"]}: {s["text"]}')
        for v in VARIANTS:
            if (v, s["id"]) not in results:
                print(f"  {v:14} missing")
                continue
            seconds, ms, text = results[(v, s["id"])]
            marks, ok = [], True
            t = totals[v]
            for term in s.get("english", []):
                right = has(text, term)
                t["english"] += 1
                t["englishOk"] += right
                if seconds < 3:
                    t["shortEnglish"] += 1
                    t["shortEnglishOk"] += right
                ok &= right
                marks.append(("ok " if right else "FAIL ") + term)
            for word in s.get("keep", []):
                kept = has(text, word)
                t["keep"] += 1
                t["keepChanged"] += not kept
                ok &= kept
                marks.append(("ok " if kept else "CHANGED ") + word)
            t["sentencesOk"] += ok
            if v != "before" and ("before", s["id"]) in results:
                t["added"].append(ms - results[("before", s["id"])][1])
            print(f'  {v:14} {seconds:4.1f} s {ms:5.0f} ms  {text}  [{", ".join(marks)}]')

    print("\nSummary (P90 added time: this variant's time minus before's, per clip, second run)")
    for v in VARIANTS:
        t = totals[v]
        added = f'{p90(t["added"]):+.0f} ms' if v != "before" else "-"
        print(f'  {v:14} English terms right {t["englishOk"]}/{t["english"]} '
              f'(clips under 3 s: {t["shortEnglishOk"]}/{t["shortEnglish"]}), '
              f'German words changed {t["keepChanged"]}/{t["keep"]}, '
              f'sentences fully right {t["sentencesOk"]}/{len(sentences)}, P90 added {added}')
    short_clips = sum(1 for s in sentences if s.get("english") and ("today", s["id"]) in results
                      and results[("today", s["id"])][0] < 3)
    if short_clips < 8:
        print(f"FAIL test set: {short_clips} clips with English terms under 3 s, at least 8 needed", file=sys.stderr)
        return 1
    if missing:
        print(f"FAIL {len(missing)} results missing, first: {missing[0]}", file=sys.stderr)
        return 1
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "check":
        return check(load(argv[1]))
    if len(argv) >= 3 and argv[0] == "build":
        return build(load(argv[1]), argv[2])
    if len(argv) >= 3 and argv[0] == "report":
        return report(load(argv[1]), argv[2])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
