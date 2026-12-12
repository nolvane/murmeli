#!/usr/bin/env python3
"""Prints the measurement tables of docs/meeting-test.md from measure.py's results.json (#112, part 1).

Usage: render.py <results.json>
"""
import json
import sys

DIARIZERS = ["sortformer", "pyannote-offline", "nemotron3-offline", "pyannote-streaming", "ls-eend", "sortformer-offline"]
ORDER = ["en", "de", "fr", "it", "es"]


def names(results):
    return sorted(results, key=lambda n: (ORDER.index(n.split("-")[0]), int(n.split("-")[1])))


def main():
    results = json.load(open(sys.argv[1]))
    print("| Meeting | Speech | Time | Peak memory | Word error rate |")
    print("|---|---|---|---|---|")
    for name in names(results):
        t = results[name]["transcription"]
        print(f"| {name} | {results[name]['minutes_of_speech']} min | {t['seconds']} s | {t['memory_mb']} MB | {'failed' if t['wer'] is None else f"{t['wer'] * 100:.1f} %"} |")
    print()
    print("| Meeting | " + " | ".join(DIARIZERS) + " |")
    print("|---|" + "---|" * len(DIARIZERS))
    for name in names(results):
        cells = []
        for d in DIARIZERS:
            r = results[name].get(d, {})
            if "der" not in r:
                cells.append("failed")
            else:
                cells.append(f"{r['der_collar_025'] * 100:.0f} % ({r['der'] * 100:.0f} %), {r['speakers']} spk, {r['seconds']} s, {r['memory_mb']} MB")
        print(f"| {name} | " + " | ".join(cells) + " |")


if __name__ == "__main__":
    main()
