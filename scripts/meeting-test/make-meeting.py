#!/usr/bin/env python3
"""Speaks a synthetic meeting script with four macOS voices (#112, part 1).

Usage: make-meeting.py <script.json> <out folder> [--repeat N]

Writes <lang>-<minutes>.wav (16 kHz mono, 16-bit), the reference speaker turns as RTTM and the spoken text as
<lang>-<minutes>.txt. `--repeat` speaks the meeting N times in a row (the 60-minute test is the 10-minute meeting six
times: fine for time, memory and speaker consistency, not for judging a summary). Nothing is recorded from a
microphone; the voices are picked by name and locale, as scripts/voices.sh does.
"""
import json
import os
import subprocess
import sys
import tempfile
import wave

RATE = 16_000
PAUSE = 0.45  # seconds of silence between turns, as in a calm meeting
VOICES = {  # four voices per language: one natural voice and three of the same family, all different speakers
    "en": [("Daniel", "en_GB"), ("Eddy", "en_US"), ("Flo", "en_GB"), ("Sandy", "en_US")],
    "de": [("Anna", "de_DE"), ("Eddy", "de_DE"), ("Flo", "de_DE"), ("Sandy", "de_DE")],
    "fr": [("Thomas", "fr_FR"), ("Eddy", "fr_FR"), ("Flo", "fr_FR"), ("Sandy", "fr_FR")],
    "it": [("Alice", "it_IT"), ("Eddy", "it_IT"), ("Flo", "it_IT"), ("Sandy", "it_IT")],
    "es": [("Mónica", "es_ES"), ("Eddy", "es_ES"), ("Flo", "es_ES"), ("Sandy", "es_ES")],
}


def installed_voices():
    out = subprocess.run(["say", "-v", "?"], capture_output=True, text=True, check=True).stdout
    voices = []
    for line in out.splitlines():
        line = line.split("#", 1)[0].rstrip()
        parts = line.rsplit(None, 1)
        if len(parts) == 2:
            voices.append((parts[0].strip(), parts[1]))
    return voices


def find_voice(name, locale, voices):
    for display, loc in voices:
        if loc == locale and (display == name or display.startswith(name + " (")):
            return display
    sys.exit(f"FAIL voice {name} ({locale}) is not installed (System Settings > Accessibility > Spoken Content)")


def speak(text, voice, folder, index):
    path = os.path.join(folder, f"{index}.wav")
    subprocess.run(["say", "-v", voice, "--file-format=WAVE", f"--data-format=LEI16@{RATE}", "-o", path, text],
                   check=True)
    with wave.open(path, "rb") as clip:
        assert clip.getframerate() == RATE and clip.getnchannels() == 1 and clip.getsampwidth() == 2, path
        return clip.readframes(clip.getnframes())


def main():
    args = sys.argv[1:]
    repeat = 1
    if "--repeat" in args:
        position = args.index("--repeat")
        repeat = int(args[position + 1])
        del args[position:position + 2]
    if len(args) != 2:
        sys.exit(__doc__)
    script = json.load(open(args[0], encoding="utf-8"))
    language = script["language"]
    voices = [find_voice(name, locale, installed_voices()) for name, locale in VOICES[language]]
    os.makedirs(args[1], exist_ok=True)

    with tempfile.TemporaryDirectory() as folder:
        clips = [speak(turn["text"], voices[turn["speaker"]], folder, i) for i, turn in enumerate(script["turns"])]

    silence = b"\x00\x00" * int(PAUSE * RATE)
    frames, rttm, text = [], [], []
    position = 0  # samples
    for _ in range(repeat):
        for turn, clip in zip(script["turns"], clips):
            samples = len(clip) // 2
            rttm.append((position / RATE, samples / RATE, turn["speaker"]))
            frames += [clip, silence]
            text.append(turn["text"])
            position += samples + len(silence) // 2
    minutes = round(position / RATE / 60)
    name = f"{language}-{minutes}"
    with wave.open(os.path.join(args[1], name + ".wav"), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(frames))
    with open(os.path.join(args[1], name + ".rttm"), "w") as out:
        for start, duration, speaker in rttm:
            out.write(f"SPEAKER {name} 1 {start:.3f} {duration:.3f} <NA> <NA> spk{speaker} <NA> <NA>\n")
    with open(os.path.join(args[1], name + ".txt"), "w", encoding="utf-8") as out:
        out.write("\n".join(text) + "\n")
    print(f"{name}: {position / RATE / 60:.1f} min, {len(rttm)} turns")


if __name__ == "__main__":
    main()
