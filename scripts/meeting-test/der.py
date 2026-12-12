#!/usr/bin/env python3
"""Diarization error rate of a hypothesis RTTM against a reference RTTM (#112, part 1).

Usage: der.py <reference.rttm> <hypothesis.rttm> [--collar 0.25]

Frame-based at 10 ms: missed speech + false alarm + speaker confusion, over the reference's speech time, with the
best one-to-one mapping of reference to hypothesis speakers. `--collar` ignores that many seconds on each side of
every reference boundary, the usual forgiveness for boundaries a voice can't mark exactly. Prints JSON.
"""
import itertools
import json
import sys

STEP = 0.01


def read(path):
    turns = []
    for line in open(path, encoding="utf-8"):
        parts = line.split()
        if len(parts) >= 8 and parts[0] == "SPEAKER":
            turns.append((float(parts[3]), float(parts[4]), parts[7]))
    return turns


def frames(turns, length):
    labels = [set() for _ in range(length)]
    for start, duration, speaker in turns:
        for i in range(int(round(start / STEP)), min(length, int(round((start + duration) / STEP)))):
            labels[i].add(speaker)
    return labels


def main():
    args = sys.argv[1:]
    collar = 0.0
    if "--collar" in args:
        position = args.index("--collar")
        collar = float(args[position + 1])
        del args[position:position + 2]
    reference, hypothesis = read(args[0]), read(args[1])
    end = max([s + d for s, d, _ in reference + hypothesis] + [0])
    length = int(end / STEP) + 1
    ref, hyp = frames(reference, length), frames(hypothesis, length)
    scored = [True] * length
    for start, duration, _ in reference:
        for edge in (start, start + duration):
            for i in range(max(0, int((edge - collar) / STEP)), min(length, int((edge + collar) / STEP))):
                scored[i] = False

    ref_speakers = sorted({s for _, _, s in reference})
    hyp_speakers = sorted({s for _, _, s in hypothesis})
    overlap = {(r, h): 0 for r in ref_speakers for h in hyp_speakers}
    for i in range(length):
        if scored[i]:
            for r in ref[i]:
                for h in hyp[i]:
                    overlap[(r, h)] += 1

    # Best one-to-one mapping: exhaustive while small, greedy beyond.
    best, best_score = {}, -1
    if len(hyp_speakers) <= 9:
        padded = hyp_speakers + [None] * len(ref_speakers)
        for chosen in itertools.permutations(padded, len(ref_speakers)):
            if len([h for h in chosen if h]) != len({h for h in chosen if h}):
                continue
            score = sum(overlap[(r, h)] for r, h in zip(ref_speakers, chosen) if h)
            if score > best_score:
                best, best_score = {h: r for r, h in zip(ref_speakers, chosen) if h}, score
    else:
        pairs = sorted(overlap.items(), key=lambda item: -item[1])
        for (r, h), _ in pairs:
            if h not in best and r not in best.values():
                best[h] = r

    total = missed = false_alarm = confusion = 0
    for i in range(length):
        if not scored[i]:
            continue
        r, h = ref[i], {best.get(x, "unmapped:" + x) for x in hyp[i]}
        total += len(r)
        missed += max(0, len(r) - len(hyp[i]))
        false_alarm += max(0, len(hyp[i]) - len(r))
        confusion += min(len(r), len(hyp[i])) - len(r & h)
    total = max(total, 1)
    der = (missed + false_alarm + confusion) / total
    print(json.dumps({"der": round(der, 4), "missed": round(missed / total, 4), "false_alarm": round(false_alarm / total, 4),
                      "confusion": round(confusion / total, 4), "reference_speakers": len(ref_speakers),
                      "hypothesis_speakers": len(hyp_speakers), "collar": collar}))


if __name__ == "__main__":
    main()
