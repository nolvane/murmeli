# Developer style model test (#100, part 1 of #80)

Can Qwen3.5 4B rewrite dictations in a developer style that keeps the wording and only writes technical terms,
commands, flags, paths and spoken symbols the way developers type them? Measured with the app's own prompt,
flow, time limit, saved prompt start and checks (`Murmeli rewrite --style-file`), not with `run.py`.
Decision: D-44 in `docs/decisions.md`. The style is not built; the owner decides on these results.

Run it again:

    scripts/test-rewriting.sh --style-file scripts/model-test/developer.json

1. [What was tested](#1-what-was-tested)
2. [Results](#2-results)
3. [What the model does](#3-what-the-model-does)
4. [What this means for building the style (#80)](#4-what-this-means-for-building-the-style-80)
5. [Tuning and the built style (#80, D-47)](#5-tuning-and-the-built-style-80-d-47)
6. [File names said without dot (#122, D-59)](#6-file-names-said-without-dot-122-d-59)

## 1. What was tested

- The candidate style (`scripts/model-test/developer.json`): the owner's decisions on #80 (plain text, wording,
  sentence order and form of address as dictated, only terms and symbols fixed), three invented worked examples
  per language.
- 28 invented developer dictations, seven per language (German in Swiss spelling, French, Italian, English):
  a command with flags, a path, a library name, an identifier, spoken symbols in the language's own words, a
  version spoken as words, a warning with a condition and a deadline or question.
- The 28 existing dictations of the model test, also in the developer style.
- Measured on a recent Apple Silicon Mac with 32 GB on 2026-12-07; one run, with one retry for lines that
  timed out (none did).

## 2. Results

| Dictations | Language | Rewritten | Sent back, by check | Median / slowest |
|---|---|---|---|---|
| Developer | de | 6 of 7, none unchanged | 1 number changed | 484 / 527 ms |
| Developer | fr | 6 of 7, 1 unchanged | 1 number changed | 426 / 507 ms |
| Developer | it | 6 of 7, 1 unchanged | 1 number changed | 404 / 474 ms |
| Developer | en | 7 of 7, 2 unchanged | none | 398 / 463 ms |
| Existing | de | 7 of 7, all unchanged | none | 856 / 943 ms |
| Existing | fr | 7 of 7, all unchanged | none | 744 / 1084 ms |
| Existing | it | 7 of 7, all unchanged | none | 659 / 768 ms |
| Existing | en | 6 of 7, all unchanged | 1 warning lost | 761 / 996 ms |

No backticks or Markdown, no "ß" in German, nothing timed out, and a restored prompt start gave the same result
as a fresh one in every language.

A fresh reader read every result: no pasted text changed a fact, number, deadline, condition, warning or form
of address. The expected terms were right in 17 of 28 developer dictations (de 4, en 5, fr 3, it 5); the three
sent back count as misses, and the four warnings (`dev-*-5`), which hold no term to fix, count as right when they
came back unchanged. "Unchanged" developer results are those warnings and `dev-en-6`, where "node eighteen"
stayed in words.

## 3. What the model does

Right every time:
- Spoken symbols in all four languages: "Bindestrich Bindestrich coverage", "tiret tiret save dev", "trattino
  trattino oneline", "dash m" become `--coverage`, `--save-dev`, `--oneline`, `-m`.
- Paths and file names: "src Schrägstrich config Schrägstrich settings Punkt json" becomes `src/config/settings.json`;
  `.gitignore`, `.env.example`, `.editorconfig`, `scripts/deploy.sh`.
- Warnings and conditions stay ("Achtung … nur verwenden, wenn alles gepusht ist").
- Ordinary text stays word for word: all 27 existing dictations it rewrote came back unchanged.

Misses:
- **Versions spoken as words** (4 of 4 lost): the model writes "Swift 6 … Swift 5.10", "PHP 8.3", "Python 3.9"
  correctly, but `RewriteCheck`'s number check counts digits only, sees new numbers and sends the result back,
  so the dictation is pasted as spoken. In English it left "node eighteen" as words. A built style needs a
  number check that accepts a number written as digits when the dictation said it in words.
- **Identifiers**: spoken "calculate total price" becomes `calculate_total_price` (snake case) in German,
  French and Italian, `userList` (camel case) in English; "api underscore timeout" became `api_timeout` where
  the test expected the constant `API_TIMEOUT`. The dictation does not say which form is meant, so
  neither is wrong as such; a project's own form would need a setting or the dictionary.
- **Product names**: lower case and npm spelling (`react-hook-form`, `react-query`, `axios`, `moment`) instead
  of "React Hook Form", "React Query", "Axios", "Moment". Chart.js and date-fns are right.
- **A language slip**: in the existing English dictation en-7 the model replaced "careful" with the German
  "Achtung". The warning check caught it and the original was pasted; the style's examples or the shared rules
  must keep that from happening before the style is built.

## 4. What this means for building the style (#80)

- Speed is no problem: about half a second for developer dictations, under 1.1 s for the slowest.
- Safe as it is: nothing wrong was pasted; every miss pasted the dictation as spoken or a harmless spelling.
- Worth it mainly for paths, flags and file names, which are right every time.
- Before building: the number check must accept spoken numbers written as digits (otherwise every version
  number is lost), and the en-7 slip needs a fix in the examples. Identifier and product name spelling could
  come from the dictionary instead of the model.

## 5. Tuning and the built style (#80, D-47)

The owner asked for 95 % correct before building (2026-12-08). Held-out dictations
(`scripts/model-test/developer-holdout.json`, 28, same kinds) were written and committed before any tuning, and
the term score is automatic: a dictation counts when every expected term is in the pasted text.

| Run | Developer dictations | Held-out dictations |
|---|---|---|
| Before tuning (section 2) | 17 of 28 | not measured |
| Conventions, a fourth example, versions accepted as digits | 25 of 28 | not measured |
| Plus camelCase in every language, a variable example | 26 of 28 | 25 of 28 |
| More rules (dashes, warning words, more library names) | 25 of 28 | 22 of 28 |
| Qwen3.5 9B with the 26-of-28 style | 25 of 28 | 26 of 28 |

The built style is the 26-of-28 one: 51 of 56 together (91 %). Every dictation was rewritten, none sent back,
and the existing dictations stayed word for word except "5 per cento" written "5%" once.

What still goes wrong:
- Library names in the makers' spelling: "axios" and "lodash" stay in lower case, "date-fns" becomes "Date-FNS".
  Whether "axios" is wrong in a sentence is debatable; the expectations were kept as written.
- In a held-out dictation, "Bindestrich t" became "--t" instead of "-t" and the "." for the current folder went
  missing: a wrong command would have been pasted.
- "Vorsicht" became "Achtung" once: the warning stays, the word changes.

The owner decided to build it at 91 % as a beta. `scripts/test-rewriting.sh` now also rewrites the 56 developer
dictations in the built style and fails when fewer keep their expected terms than the 51 of the baseline.

## 6. File names said without dot (#122, D-59)

"open main ts" stayed two words: nothing in the style said that a file name may be said without "dot". One clause was
added to the style text ("also a file name said with its extension but without dot (main ts becomes main.ts), while
ordinary words stay words"), and one worked example per language got a no-dot file name (app.tsx, api.ts, settings.py,
cart.js) instead of a fifth example, since more rules made the model worse in D-47.

New dictations, measured on 2026-12-11: 12 in developer.json (per language two with no-dot file names, one of them
with two, and one sentence with words that look like an extension, such as "Das geht in Ordnung" or "Let's go live")
and 8 held-out ones in developer-holdout.json, written before the first run.

| | Before | After |
|---|---|---|
| Developer dictations with all expected terms | 51 of 56 | 71 of 76 |
| Of the 56 earlier ones | 51 | 51 (none lost a term) |
| New dictations | | 12 of 12 |
| New held-out dictations | | 8 of 8 |
| Formal, informal and short | baseline | unchanged counts |

- Every no-dot file name came out joined (main.ts, index.html and styles.css, server.py and requirements.txt, main.go),
  and every sentence with extension-like words came out as dictated.
- In Italian the model wrote utils.py and config.json right, but the check sent them back: the name tagger took
  "Apri utils py" and "routes ts stamattina" for names. In the developer style a name now counts as kept when all its
  words are in the rewrite (`RewriteCheck`, D-59).
- The held-out "docker build Bindestrich t web Punkt" still comes out wrong, now as "--target web" instead of "--t web".
  "--target" picks a build stage, another command than the "-t" (tag) said, and the "." is still lost; it counts as
  missed both times (5 of the 56 earlier dictations miss a term, as before).
- "à la ligne vingt" came out as "à la ligne 20", although other numbers stay as dictated; the Italian "alla riga
  dodici" stayed in words. The number is the same.
