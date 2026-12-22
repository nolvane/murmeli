#!/usr/bin/env python3
"""Measures transcription and speaker separation on the spoken test meetings (#112, part 1).

Usage: measure.py --audio <folder> --out <folder> --fluidaudio <fluidaudiocli> --murmeli <Murmeli> [--only en-9,de-10]
       measure.py --audio <folder> --out <folder> --murmeli <Murmeli> --meeting-cutter [--earliest 8] [--only en-9]

With --meeting-cutter (#275, D-139) it only compares the word error rate of a meeting's pieces: cut at 30 s as before
(`transcribe-file --piece-seconds 30 --search-seconds 6`) and at the first pause after --earliest seconds (default 8).

For every <name>.wav in the audio folder (made by make-meeting.py): Murmeli's own file transcription (time, peak
memory, word error rate against the spoken text) and each diarizer of FluidAudio's command-line tool (time, peak
memory, speakers found, diarization error rate against the reference turns, with no collar and with 0.25 s).
Writes results.json to the out folder and prints one line per run. The models download on the first run.
"""
import json
import os
import re
import subprocess
import sys
import time
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
DIARIZERS = {
    # name: (arguments after the audio file, output kind)
    "pyannote-offline": (["process", "{audio}", "--mode", "offline", "--output", "{out}.json"], "json"),
    "pyannote-streaming": (["process", "{audio}", "--mode", "streaming", "--output", "{out}.json"], "json"),
    "sortformer": (["sortformer", "{audio}", "--output", "{out}.json"], "json"),
    "sortformer-offline": (["sortformer", "{audio}", "--offline", "--output", "{out}.json"], "json"),
    "ls-eend": (["lseend", "{audio}", "--output", "{out}.json"], "json"),
    "nemotron3-offline": (["nemotron3-diarize", "{audio}", "--variant", "offline", "--output", "{out}.rttm"], "rttm"),
}


def timed(command, log):
    """Runs a command under /usr/bin/time -l; returns (seconds, peak memory in MB, exit code)."""
    start = time.monotonic()
    with open(log, "w") as out:
        code = subprocess.run(["/usr/bin/time", "-l"] + command, stdout=out, stderr=subprocess.STDOUT).returncode
    seconds = time.monotonic() - start
    text = open(log, errors="replace").read()
    match = re.search(r"(\d+)\s+maximum resident set size", text)
    return seconds, (int(match.group(1)) / 1_048_576 if match else None), code


def segments_to_rttm(json_path, rttm_path, name):
    data = json.load(open(json_path))
    segments = data.get("segments") or data.get("results", {}).get("segments") or []
    with open(rttm_path, "w") as out:
        for s in segments:
            start = s.get("startTimeSeconds", s.get("start", s.get("startTime")))
            end = s.get("endTimeSeconds", s.get("end", s.get("endTime")))
            speaker = s.get("speakerId", s.get("speaker", s.get("speakerIndex")))
            if start is None or end is None or speaker is None:
                continue
            out.write(f"SPEAKER {name} 1 {float(start):.3f} {float(end) - float(start):.3f} <NA> <NA> {str(speaker).replace(' ', '_')} <NA> <NA>\n")
    return len(segments)


def words(text):
    text = unicodedata.normalize("NFKC", text).lower()
    text = re.sub(r"[^\w\s']", " ", text)
    return text.split()


def wer(reference, hypothesis):
    r, h = words(reference), words(hypothesis)
    previous = list(range(len(h) + 1))
    for i, rw in enumerate(r, 1):
        current = [i] + [0] * len(h)
        for j, hw in enumerate(h, 1):
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (rw != hw))
        previous = current
    return previous[-1] / max(len(r), 1)


def der(reference, hypothesis, collar):
    out = subprocess.run([sys.executable, "-I", os.path.join(HERE, "der.py"), reference, hypothesis, "--collar", str(collar)],
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def main():
    args = sys.argv[1:]
    def value(flag):
        return args[args.index(flag) + 1] if flag in args else None
    audio, out, fluidaudio, murmeli = value("--audio"), value("--out"), value("--fluidaudio"), value("--murmeli")
    cutter = "--meeting-cutter" in args
    if not (audio and out and murmeli and (fluidaudio or cutter)):
        sys.exit(__doc__)
    only = set((value("--only") or "").split(",")) - {""}
    os.makedirs(out, exist_ok=True)
    results_path = os.path.join(out, "results.json")
    results = json.load(open(results_path)) if os.path.exists(results_path) else {}

    if murmeli and subprocess.run([murmeli, "tools"], capture_output=True, text=True).stdout.strip() != "MURMELI_TOOLS_ACTIVE":
        sys.exit(f"{murmeli} has no command-line tools: build it with TOOLS=1 scripts/build-app.sh")
    names = sorted(f[:-4] for f in os.listdir(audio) if f.endswith(".wav"))
    for name in names:
        if only and name not in only:
            continue
        wav, reference = os.path.join(audio, name + ".wav"), os.path.join(audio, name + ".rttm")
        language = name.split("-")[0]
        entry = results.setdefault(name, {})
        minutes = sum(float(line.split()[4]) for line in open(reference)) / 60
        if cutter:
            spoken = open(os.path.join(audio, name + ".txt")).read()
            row = {}
            for label, extra in [("30 s", []), ("first pause after " + (value("--earliest") or "8") + " s",
                                                 ["--earliest", value("--earliest") or "8"])]:
                command = [murmeli, "transcribe-file", wav, "--piece-seconds", "30", "--search-seconds", "6",
                           "--languages", language] + extra
                done = subprocess.run(command, capture_output=True, text=True)
                row[label] = None if done.returncode != 0 else round(wer(spoken, done.stdout), 4)
            entry["meeting_cutter"] = row
            print(name, "meeting cutter", row, flush=True)
            json.dump(results, open(results_path, "w"), indent=2, sort_keys=True)
            continue

        # Murmeli's pipeline on the whole file, as "Transcribe file…" runs it (#117).
        transcript = os.path.join(out, f"{name}.murmeli.txt")
        log = os.path.join(out, f"{name}.murmeli.log")
        with open(transcript, "w") as text_out:
            start = time.monotonic()
            code = subprocess.run(["/usr/bin/time", "-l", murmeli, "transcribe", wav, "--languages", language],
                                  stdout=text_out, stderr=open(log, "w")).returncode
            seconds = time.monotonic() - start
        match = re.search(r"(\d+)\s+maximum resident set size", open(log, errors="replace").read())
        entry["transcription"] = {"seconds": round(seconds, 1), "memory_mb": round(int(match.group(1)) / 1_048_576) if match else None,
                                  "exit": code, "wer": None if code != 0 else round(wer(open(os.path.join(audio, name + ".txt")).read(), open(transcript).read()), 4)}
        print(name, "transcription", entry["transcription"], flush=True)

        for diarizer, (template, kind) in DIARIZERS.items():
            base = os.path.join(out, f"{name}.{diarizer}")
            command = [fluidaudio] + [part.format(audio=wav, out=base) for part in template]
            seconds, memory, code = timed(command, base + ".log")
            row = {"seconds": round(seconds, 1), "memory_mb": round(memory) if memory else None, "exit": code}
            hypothesis = base + ".rttm"
            if code == 0 and kind == "json" and os.path.exists(base + ".json"):
                segments_to_rttm(base + ".json", hypothesis, name)
            if code == 0 and os.path.exists(hypothesis) and os.path.getsize(hypothesis) > 0:
                strict, forgiving = der(reference, hypothesis, 0), der(reference, hypothesis, 0.25)
                row.update({"der": strict["der"], "der_collar_025": forgiving["der"], "speakers": strict["hypothesis_speakers"],
                            "missed": strict["missed"], "false_alarm": strict["false_alarm"], "confusion": strict["confusion"]})
            entry[diarizer] = row
            print(name, diarizer, row, flush=True)
        entry["minutes_of_speech"] = round(minutes, 1)
        json.dump(results, open(results_path, "w"), indent=2, sort_keys=True)


if __name__ == "__main__":
    main()
