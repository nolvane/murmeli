# Meeting test: transcription and speaker separation (#112, part 1)

Measured on 2026-12-12 on the owner's Mac (Apple Silicon), for D-81. This page records numbers only; the app does
not change with it.

Contents:
1. [What was measured](#1-what-was-measured)
2. [Transcription](#2-transcription)
3. [Speaker separation](#3-speaker-separation)
4. [Licences](#4-licences)
5. [What this does not cover](#5-what-this-does-not-cover)
6. [Meeting pieces](#6-meeting-pieces-275-d-139)
7. [How to run it again](#7-how-to-run-it-again)

## 1. What was measured

1.1. Ten synthetic meetings: one work meeting per language (English, German, French, Italian, Spanish), written for
the test with fictional people and organisations (`scripts/meeting-test/meetings/`), each spoken by four macOS
voices with a 0.45 s pause between turns (`make-meeting.py`). Each meeting once (7 to 9 minutes of speech) and six
times in a row (42 to 55 minutes), as the stand-in for an hour. Nobody was recorded.

1.2. Transcription: Murmeli's own file transcription (`Murmeli transcribe`, the pipeline of "Transcribe file…",
#117), release build, on the whole file. Word error rate against the spoken text, after lower-casing and removing
punctuation.

1.3. Speaker separation: the six diarizers of FluidAudio's command-line tool (the version Murmeli builds with),
each on the whole file. Diarization error rate (missed speech, false alarm and wrong speaker, over the speech time)
against the reference turns, with the best mapping of speakers, given with a 0.25 s collar and, in brackets,
without one (`der.py`). Peak memory from `/usr/bin/time -l`. The models were downloaded and compiled before these runs.

## 2. Transcription

| Meeting | Speech | Time | Peak memory | Word error rate |
|---|---|---|---|---|
| en-9 | 8.2 min | 1.1 s | 164 MB | 5.1 % |
| en-53 | 49.0 min | 4.9 s | 327 MB | 5.6 % |
| de-10 | 9.1 min | 1.2 s | 167 MB | 3.9 % |
| de-59 | 54.5 min | 5.6 s | 349 MB | 3.8 % |
| fr-8 | 7.3 min | 1.0 s | 163 MB | 9.5 % |
| fr-48 | 43.6 min | 5.1 s | 319 MB | 9.2 % |
| it-9 | 8.0 min | 0.9 s | 162 MB | 4.3 % |
| it-52 | 47.9 min | 5.2 s | 329 MB | 4.0 % |
| es-8 | 7.0 min | 0.9 s | 162 MB | 3.5 % |
| es-46 | 42.3 min | 4.5 s | 307 MB | 4.1 % |

2.1. Close to an hour of meeting is transcribed in about 5 s with about 350 MB at its peak; the word error rate is 3.5 to
5.6 % in English, German, Italian and Spanish and about 9 % in French. It is an upper bound: a number the
transcript writes another way than the script ("18,400" for "18400") counts as an error. Time and memory are no reason to transcribe in
windows; windows matter only so a crash loses little and Stop is quick (part 2).

## 3. Speaker separation

Each cell: error rate with a 0.25 s collar (without collar), speakers found (four spoke), time, peak memory.

| Meeting | sortformer | pyannote-offline | nemotron3-offline | pyannote-streaming | ls-eend | sortformer-offline |
|---|---|---|---|---|---|---|
| en-9 | 6 % (11 %), 4 spk, 32.5 s, 356 MB | 18 % (23 %), 4 spk, 1.6 s, 322 MB | 22 % (26 %), 3 spk, 0.7 s, 143 MB | 31 % (36 %), 3 spk, 3.2 s, 300 MB | 43 % (48 %), 2 spk, 1.5 s, 121 MB | 54 % (56 %), 4 spk, 0.8 s, 147 MB |
| en-53 | 4 % (9 %), 4 spk, 191.9 s, 813 MB | 18 % (23 %), 4 spk, 9.0 s, 524 MB | 26 % (30 %), 3 spk, 3.6 s, 620 MB | 32 % (37 %), 3 spk, 16.6 s, 1179 MB | 43 % (50 %), 2 spk, 8.1 s, 414 MB | 63 % (66 %), 4 spk, 3.8 s, 605 MB |
| de-10 | 37 % (39 %), 4 spk, 35.3 s, 365 MB | 15 % (19 %), 4 spk, 1.8 s, 325 MB | 22 % (25 %), 3 spk, 0.7 s, 153 MB | 43 % (46 %), 3 spk, 3.3 s, 316 MB | 43 % (50 %), 3 spk, 1.5 s, 128 MB | 56 % (59 %), 4 spk, 0.8 s, 156 MB |
| de-59 | 11 % (14 %), 4 spk, 212.5 s, 870 MB | 16 % (20 %), 4 spk, 9.7 s, 534 MB | 24 % (27 %), 3 spk, 4.0 s, 681 MB | 31 % (35 %), 3 spk, 18.4 s, 1286 MB | 48 % (55 %), 3 spk, 8.5 s, 452 MB | 69 % (71 %), 4 spk, 4.3 s, 662 MB |
| fr-8 | 4 % (9 %), 4 spk, 29.0 s, 346 MB | 18 % (23 %), 4 spk, 1.5 s, 320 MB | 18 % (22 %), 4 spk, 0.6 s, 133 MB | 47 % (51 %), 2 spk, 2.8 s, 280 MB | 37 % (44 %), 2 spk, 1.2 s, 115 MB | 50 % (54 %), 4 spk, 0.7 s, 137 MB |
| fr-48 | 3 % (8 %), 4 spk, 177.1 s, 756 MB | 17 % (22 %), 4 spk, 8.9 s, 539 MB | 10 % (14 %), 4 spk, 3.2 s, 558 MB | 44 % (48 %), 2 spk, 16.4 s, 1070 MB | 37 % (46 %), 2 spk, 6.9 s, 377 MB | 66 % (69 %), 4 spk, 3.4 s, 546 MB |
| it-9 | 12 % (16 %), 4 spk, 32.0 s, 354 MB | 12 % (17 %), 4 spk, 1.7 s, 321 MB | 22 % (25 %), 3 spk, 0.7 s, 141 MB | 38 % (42 %), 3 spk, 3.1 s, 292 MB | 40 % (47 %), 3 spk, 1.3 s, 119 MB | 49 % (51 %), 4 spk, 0.7 s, 144 MB |
| it-52 | 3 % (7 %), 4 spk, 188.3 s, 795 MB | 11 % (16 %), 4 spk, 9.3 s, 510 MB | 22 % (26 %), 3 spk, 3.5 s, 601 MB | 36 % (40 %), 3 spk, 17.1 s, 1145 MB | 52 % (61 %), 3 spk, 7.5 s, 403 MB | 66 % (68 %), 4 spk, 3.7 s, 586 MB |
| es-8 | 4 % (9 %), 4 spk, 27.6 s, 343 MB | 13 % (18 %), 4 spk, 1.4 s, 316 MB | 7 % (11 %), 4 spk, 0.6 s, 132 MB | 30 % (35 %), 3 spk, 2.8 s, 276 MB | 51 % (59 %), 2 spk, 1.1 s, 113 MB | 50 % (53 %), 4 spk, 0.7 s, 134 MB |
| es-46 | 3 % (8 %), 4 spk, 169.8 s, 737 MB | 14 % (19 %), 4 spk, 7.8 s, 492 MB | 7 % (11 %), 4 spk, 3.1 s, 540 MB | 30 % (34 %), 3 spk, 15.3 s, 1038 MB | 51 % (60 %), 3 spk, 6.8 s, 366 MB | 63 % (66 %), 4 spk, 3.3 s, 529 MB |

3.1. By the median, streaming Sortformer is best (4 %), but its worst meeting is 37 % (de-10), it takes about 3.5
minutes per hour of audio, and it is built for at most four speakers (its model card; every test meeting had four).

3.2. The pyannote offline pipeline (community-1, VBx clustering) is the steadiest: 11 to 18 % on every meeting,
always four speakers found, about 10 s and 540 MB per hour. It clusters any number of speakers by design; this
test had four, so more is not measured.

3.3. Nemotron 3 (offline) is among the fastest but found only three of the four speakers in six of ten meetings.
Streaming pyannote (30 to 47 %), LS-EEND (37 to 52 %) and offline Sortformer (49 to 69 %) get far more of the time
wrong.

3.4. Recommendation for part 3: the pyannote offline pipeline, run on the "Others" stream when a meeting stops,
because its worst case (18 % with the collar, 23 % without) is far better than Sortformer's (37 %, 39 %) and it is not
built for a fixed number of speakers. Streaming
Sortformer stays the candidate for live speaker labels, if that is ever wanted.

## 4. Licences

Read on the model cards on Hugging Face on 2026-12-12. Every model tested clearly allows this use; CC-BY-4.0 asks
for credit, which part 3 adds to `THIRD_PARTY_NOTICES.md` for the model it ships.

| Model | Hugging Face repository | Licence |
|---|---|---|
| pyannote community-1 (segmentation, embedding, PLDA), offline and streaming | `FluidInference/speaker-diarization-coreml` | CC-BY-4.0 |
| Sortformer 4 speakers v2.1, streaming and offline | `FluidInference/diar-streaming-sortformer-coreml` | CC-BY-4.0 |
| LS-EEND | `FluidInference/ls-eend-coreml` | MIT |
| Nemotron 3 diarization | `FluidInference/nemotron-3-diarization-coreml` | OpenMDW-1.1 |
| Parakeet (transcription, already in the app) | as in D-17 | CC-BY-4.0 |

## 5. What this does not cover

5.1. Real voices. The four voices of a language come from text-to-speech, three of them from one voice family, with
no overlap, no noise and no room. Real meetings will separate differently; part 3 checks a real call by hand.

5.2. The summary (AC1's summary time, AC2's reader verdicts): measured with part 4, where the summary prompt is
built, and added to this page then.

5.3. Echo (remote voices on the Mac's speakers picked up by the microphone) and transcribing in windows while
recording: part 2, which builds the two sources.

5.4. The 60-minute meetings repeat the 10-minute one six times: right for time, memory and whether a speaker keeps
one label for an hour, not for judging a summary.

## 6. Meeting pieces (#275, D-139)

Measured on 2026-12-20 with `measure.py --meeting-cutter` on the five short meetings: the meeting's cutter on the
whole file (`Murmeli transcribe-file --piece-seconds 30 --search-seconds 6 [--earliest N]`), word error rate.

| Meeting | 30 s | 8 s | 12 s | 15 s | 20 s |
|---|---|---|---|---|---|
| en-9 | 5.75 % | 5.75 % | 5.37 % | 5.60 % | 5.60 % |
| de-10 | 3.95 % | 4.42 % | 3.79 % | 3.55 % | 4.27 % |
| fr-8 | 8.93 % | 9.09 % | 11.80 % | 8.21 % | 8.61 % |
| it-9 | 4.08 % | 4.33 % | 4.00 % | 3.50 % | 3.25 % |
| es-8 | 4.43 % | 4.43 % | 4.26 % | 4.02 % | 4.10 % |

Only 15 s is better than 30 s in every language; meetings use it.

Measured again on 2026-12-22 with the stricter pause of #282 (D-144), same files, 30 s and then 15 s: de-10 3.95 % and 3.63 %, en
5.75 % and 5.45 %, es 4.43 % and 4.10 %, fr 8.93 % and 7.97 %, it 4.08 % and 3.16 %. Still better than 30 s in every language.
Against the 15 s of the table, en, fr and it are better, and de-10 and es-8 have one wrong word more each (of about 1,250).

## 7. How to run it again

```bash
python3 scripts/meeting-test/make-meeting.py scripts/meeting-test/meetings/en.json <audio folder> [--repeat 6]
python3 scripts/meeting-test/measure.py --audio <audio folder> --out <out folder> --fluidaudio <fluidaudiocli> --murmeli build/tools/Murmeli.app/Contents/MacOS/Murmeli
python3 scripts/meeting-test/render.py <out folder>/results.json
```

Murmeli is the tools build (`TOOLS=1 scripts/build-app.sh`, D-154). `fluidaudiocli` is built from the FluidAudio checkout Murmeli resolves (`swift build -c release --product
fluidaudiocli` in a copy of it, with its default traits). The audio stays in the folder you give, outside the
repository; `scripts/meeting-test/results.json` holds the numbers of sections 2 and 3; those of section 6 are not in it.
