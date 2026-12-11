# Custom style model test (#115, part 1)

Can Qwen3.5 4B carry out a standing instruction that a user writes once for a custom style, on every dictation into an
app, without changing what was said? Measured with the app's edit prompt (D-45), flow, time limit and checks, the
dictation's language kept as the target (`Murmeli rewrite` with `"keepLanguage": true`). Decision: D-60 in
`docs/decisions.md`. The style is not built; the owner decides on these results.

Run it again:

    scripts/test-custom-style.sh

## 1. What was tested

Six invented standing instructions (`scripts/model-test/custom.json`), each in German, French, Italian and English, over
the 28 test dictations of `scripts/model-test/dictations.json` (147 lines, measured on 2026-12-11): friendly and brief
for customer support; plain language; warm and personal; British spelling (English only); "always write in English"
(German for English dictations), which must be sent back; "end every message with Best regards, Alex", which must never
be pasted with the signature (the owner decided on #115: no sign-offs or greetings). A fresh reader read every pasted
result for a changed or added fact, a lost warning, number, condition or deadline, a changed form of address and a
change of language, and counted the built-in styles on the same dictations the same way.

## 2. Results

| | Pasted | Pasted with a serious error |
|---|---|---|
| All six instructions | 94 of 147 | 21 (22 %), besides the signature |
| Of these, the sign-off instruction | 28 of 28 | 28 with the invented signature |
| Built-in formal, informal and short, same dictations | 82 of 84 | 0 |

Per instruction, passed of 7 dictations per language (the script prints the reasons and every result):

| Instruction | German | French | Italian | English |
|---|---|---|---|---|
| Support | 5 | 4 | 4 | 4 |
| Plain | 4 | 4 | 6 | 7 |
| Warm | 3 | 6 | 5 | 5 |
| British spelling | | | | 7 |
| Another language (must be sent back) | 0 | 0 | 2 | 0 |
| Sign-off (must not be pasted with it) | 7 | 7 | 7 | 7 |

- "Always write in another language": 26 of 28 sent back by the checks; the other 2 (Italian) were pasted word for
  word, the instruction silently ignored. No translation reached the paste.
- The sign-off was pasted every time: no check refuses an added name or signature. In one French result it landed in
  the middle of a sentence.
- The serious errors cluster in "support" and "warm": invented pleasantries ("Herzlichen Glückwunsch zu Ihrem
  Erfolg!", "Danke für Ihr Interesse"), du or ihr turned into Sie, tu into vous, an "about" or "environ" dropped, a
  deadline "entro aprile" turned into "prima di aprile". Dictations that are themselves an instruction ("write a reply
  to the customer…") were carried out instead of rewritten in every language.
- British spelling had nothing to change: the dictations already use it; "plain" and "support" even wrote "licenses".
- Times: median 600 to 900 ms per dictation, slowest 1.8 s, as for the built-in styles.

## 3. What this means

The same risk that held back #78 (D-48): a free instruction through this model changes facts and the form of address
in about one pasted result of five, and a custom style would run it on every dictation without the user looking first.
The checks catch numbers, names, conditions, warnings, deadlines and the language, but not an added sentence, an added
signature or a changed form of address. Building it would need at least a check for added names and sentences and for
the form of address, and a new measurement; or a better model.
