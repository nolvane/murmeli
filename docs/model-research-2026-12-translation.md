# Model research: translation (#65), December 2026

Which local model could translate Murmeli dictations better than Qwen3.5 4B? Researched on 2026-12-08,
with one candidate measured. Research only: no app code changes.

1. [Result](#1-result)
2. [Measured: Qwen3.5 9B against Qwen3.5 4B](#2-measured-qwen35-9b-against-qwen35-4b)
3. [Ranked candidates](#3-ranked-candidates)
4. [Ruled out](#4-ruled-out)
5. [What a model test of the next candidate needs](#5-what-a-model-test-of-the-next-candidate-needs)
6. [Sources](#6-sources)

## 1. Result

**Recommendation: stay with Qwen3.5 4B and keep translation set aside.** No model available today passes the
owner's gate for #65 (per language at least the rewriting baseline of 95 % passed, and no serious error found
by a fresh reader) at a download size that makes sense.

- The best candidate, **Qwen3.5 9B**, was measured with the app's own pipeline: it **halves the serious errors**
  (28 instead of 59 in the same blind reading) but still fails the gate: French 86 % and Italian 89 % passed the
  check (gate 95 %), and about 1 in 8 used translations has a serious error.
- It costs **5.7 GB more download** (or 3.0 GB more if it replaced the 4B for rewriting too) and is **2.4 times
  slower**, which puts short dictations at risk of the time limit on an M1 Pro (not measured there).
- **Next attempt:** when Alibaba ships the promised small Qwen4 models (no date; only Qwen4-35B-A3B is out,
  since 2026-12-03). They likely keep the same chat format, so the existing test runs in about an hour.

## 2. Measured: Qwen3.5 9B against Qwen3.5 4B

Same 252 translations as #65 part 1 (28 dictations into the other three languages, three styles), built from
branch `issue-65-translate` (`Murmeli rewrite` with `--model`), on a recent Apple Silicon Mac, not on an
M1 Pro. The 4B run reproduced the numbers of 2026-12-06 exactly, so the setup matches.
`unsloth/Qwen3.5-9B-GGUF`, file `Qwen3.5-9B-Q4_K_M.gguf`, downloaded to a scratch folder for this test only.

| | Qwen3.5 4B | Qwen3.5 9B |
|---|---|---|
| Download (Q4_K_M) | 2.7 GB | 5.7 GB |
| Memory with the model (estimate: file plus context) | about 3 GB | about 6.5 GB |
| Passed the check, German source | 61 of 63 (97 %) | 61 of 63 (97 %) |
| French source | 54 of 63 (86 %) | 54 of 63 (86 %) |
| Italian source | 52 of 63 (83 %) | 56 of 63 (89 %) |
| English source | 63 of 63 (100 %) | 63 of 63 (100 %) |
| Time per translation, median / P90 / slowest | 0.78 / 1.14 / 4.5 s | 1.85 / 3.14 / 4.07 s |
| Ran out of time | 1 (the warm-up line) | 0 |
| Serious errors, blind fresh reading | 59 of 230 used (26 %) | 28 of 234 used (12 %) |

**Blind reading.** Two fresh readers (one for German and English sources, one for French and Italian) got each
item with both translations as X and Y in random order, without knowing which model wrote which. They were
stricter than the reader of 2026-12-06 (who found 38 to 41 for the 4B), so only the comparison within this
reading counts. 7 flags per model are borderline ("before Friday" as "bis Freitag" / "entro venerdì").

| Serious errors by source language | 4B | 9B |
|---|---|---|
| German | 13 | 6 |
| English | 23 | 17 |
| French | 12 | 1 |
| Italian | 11 | 4 |

What the 9B fixes: "halb zehn" is 9:30 in 5 of 6 translations (the 4B mostly wrote 10:00 or 10:30), "à la place" no longer becomes
"in piazza", "over budget by about 2000" stays an overrun, the polite form holds in Italian.
What it keeps getting wrong: 15 of its 28 errors are two dictations, "drop the setup fee" as "reduce" (9 of 9
translations) and "before Friday" as "by Friday" (6). A rule in the prompt might fix both, but that is a prompt
change with its own test.

**Speed on an M1 Pro (estimate, not measured):** text generation is limited by memory bandwidth, so the 9B is
roughly 2 to 2.5 times slower than the 4B on any Mac. The time limit is 4 s plus 25 ms per word (at most 12 s), so
a 20-word dictation has 4.5 s. The 9B already needed up to 4.1 s on this Mac; on an older, slower Mac short
dictations would run out of time more often, and the original would be pasted instead.

## 3. Ranked candidates

All run in llama.cpp as GGUF on Apple Silicon. Sizes are Q4_K_M files. Speed is relative to Qwen3.5 4B.

| Rank | Model | Download | Speed | Translation quality (published) | Licence | Fits the app |
|---|---|---|---|---|---|---|
| 1 | Qwen3.5 9B | 5.7 GB | 2.4× slower (measured) | WMT24++ 72.6 vs 66.6 for the 4B (XCOMET-XXL, 55 languages); measured above | Apache 2.0 | Yes, same chat format and prompt; fails the gate |
| 2 | Gemma 4 12B Unified (2026-06-03) | about 7.4 GB | about 3× slower (estimate from size) | No translation score published; multilingual MMMLU 83.4 vs 81.2 for Qwen3.5 9B | Apache 2.0 | Needs Gemma's chat format in `RewritePrompt` and a new prompt-state cache test; not measured |
| 3 | TranslateGemma 12B (2026-01-15) | about 7.3 GB | about 3× slower (estimate) | WMT24++ MetricX 3.60, COMET 83.5 (55 languages) | Gemma Terms of Use | Translation only, fixed template with language codes: no formal/informal/short style, so it would need the 4B for the style as a second step (two models, 10 GB) |
| 4 | Gemma 4 E4B | about 5.3 GB | about 1.5× slower (estimate) | MMMLU 76.6, about the same as Qwen3.5 4B (76.1) | Apache 2.0 | Larger download for no clear gain |
| 5 | TranslateGemma 4B | about 2.5 GB | about the same | WMT24++ MetricX 5.32, COMET 81.6 (clearly behind the 12B) | Gemma Terms of Use | Translation only, no styles; same problem as rank 3 |
| 6 | Ministral 3 8B | about 5 GB | about 2× slower (estimate) | No translation score published | Apache 2.0 | Its 3B sibling invented facts in the D-29 test (about 30 serious errors in 72), low expectation |

The **Gemma Terms of Use** allow shipping in a free app, but every user must get the use restrictions passed on,
and Google may restrict use of the model. Apache 2.0 has no such conditions, so the Qwen and Gemma 4 models are
preferred.

## 4. Ruled out

- **Hy-MT2 7B** (Tencent, 2026): strong claims for translation, 4.6 GB, but the Tencent HY Community License
  does not apply in the European Union; Murmeli is offered there.
- **Tower+ 2B / 9B** (Unbabel, 2025): CC BY-NC-SA 4.0, non-commercial. No newer Tower model found.
- **Aya Expanse 8B and Tiny Aya** (Cohere): non-commercial licence (CC BY-NC) as far as known; not re-checked
  for this report.
- **Seed-X 7B** (ByteDance, 2025): built for Chinese and English to other languages, translation only, no styles.
- **Qwen4-35B-A3B** (2026-12-03, Apache 2.0): about 20 GB at Q4, far above the app's range. Smaller Qwen4
  models are announced without a date.

Any of these would first need its licence recorded in `docs/decisions.md`, as the project requires.

## 5. What a model test of the next candidate needs

For a model with the same chat format (Qwen4 small models, likely):

1. Download the Q4_K_M GGUF to a scratch folder (never Murmeli's `Models` folder).
2. Build `issue-65-translate` (`SIGN_IDENTITY=- scripts/build-app.sh`), generate the 252 lines (each dictation
   into the other three languages in three styles, grouped by source, target and style), and run
   `Murmeli rewrite --input <file> --model <file.gguf>` for the candidate and for the 4B.
3. Score per source language against the gate (95 % passed), and have fresh readers read both blind, X and Y in
   random order, as above.
4. Run it once on an M1 Pro as well: the time limit is the open risk for every larger model.
5. Before shipping: record the licence in `docs/decisions.md`, pin the file (commit, size, SHA-256) like
   `ModelFile.rewriting`, and update `SECURITY.md` and the README for the new download.

For a model with another chat format (Gemma 4 12B): first a code change on the branch so `RewritePrompt` can render
that format, and a check that saving and restoring the prompt state works for that model.

Cost of the measurement in this report: one 5.7 GB download, about 20 minutes of model time, two blind readings.

## 6. Sources

- Issue [#65](https://github.com/nolvane/murmeli/issues/65), D-29 and D-30 in `docs/decisions.md`, `docs/model-test-2026-12.md`.
- [Qwen3.5 4B model card](https://huggingface.co/Qwen/Qwen3.5-4B), [Qwen3.5 9B model card](https://huggingface.co/Qwen/Qwen3.5-9B) (Apache 2.0, WMT24++), [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF).
- [Gemma 4 model card](https://gemma.ai/models/gemma-4/model-card/), [Gemma releases](https://gemma.ai/models/releases/), [Gemma 4 under Apache 2.0](https://the-decoder.com/googles-gemma-4-is-now-available-with-apache-2-0-licensing-for-the-first-time/), [bartowski/gemma-4-12B-it-GGUF](https://huggingface.co/bartowski/gemma-4-12B-it-GGUF), [ggml-org/gemma-4-e4b-it-GGUF](https://huggingface.co/ggml-org/gemma-4-e4b-it-GGUF).
- [TranslateGemma 4B model card](https://huggingface.co/google/translategemma-4b-it), [TranslateGemma technical report](https://arxiv.org/abs/2601.09012), [Gemma Terms of Use](https://ai.google.dev/gemma/terms), [TranslateGemma GGUF](https://huggingface.co/anilb/translategemma-gguf).
- [Tencent Hy-MT2 7B](https://huggingface.co/tencent/Hy-MT2-7B), [Tower+ paper](https://arxiv.org/abs/2506.17080), [Tower Plus 9B](https://featherless.ai/models/Unbabel/Tower-Plus-9B), [Seed-X paper](https://arxiv.org/abs/2507.13618).
- [Ministral 3 8B Instruct](https://huggingface.co/mistralai/Ministral-3-8B-Instruct-2512), [Qwen4 open weights (heise)](https://www.heise.de/en/news/Qwen4-opens-up-Alibaba-releases-model-with-open-weights-11549776.html).
