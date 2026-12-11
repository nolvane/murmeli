# Chat, precise and technical styles, model test (#116, part 1)

Three candidate styles measured with the app's prompt, flow, time limit and checks (`scripts/test-rewriting.sh
--style-file`), on their own dictations and on the 28 shared test dictations. Decision: D-61 in `docs/decisions.md`.
None is offered in Settings yet.

Run it again:

    scripts/test-rewriting.sh --style-file scripts/model-test/precise.json

## 1. What was tested

- Chat (`scripts/model-test/chat.json`): short, casual sentences; a greeting word dropped and the name kept (the owner's
  decision on #116); no greeting or sign-off added; no question made out of a statement.
- Precise (`precise.json`): the form of address kept; complete, unambiguous full sentences; nothing added. Not a legal
  review.
- Technical (`technical.json`, English only): short sentences, active voice, one instruction per sentence. Its rules
  are written in this project's own words; nothing is taken from any specification.

Each has four worked examples per language and four or five dictations of its own with the facts that must stay.
Measured on 2026-12-11; a fresh reader read every result.

## 2. Results

Shared dictations, rewritten (the rest sent back by the checks), next to the built-in styles' baseline:

| Language | Chat | Precise | Technical | Formal | Informal | Short |
|---|---|---|---|---|---|---|
| German | 6 of 7 | 7 of 7 | | 7 | 7 | 7 |
| French | 6 of 7 | 7 of 7 | | 7 | 6 | 7 |
| Italian | 7 of 7 | 7 of 7 | | 6 | 7 | 7 |
| English | 7 of 7 | 7 of 7 | 5 of 7 | 7 | 7 | 7 |

| | Own dictations with every expected term | Pasted with a serious error |
|---|---|---|
| Chat | 16 of 16 | 1 of 41 |
| Precise | 16 of 16 | 0 of 44 |
| Technical | 5 of 5 | 3 of 10 |
| Built-in formal, informal, short | | 0 of 82 |

- Precise: every pasted result kept its form of address. Three warnings dictated in the infinitive ("die Leiter nur
  benutzen") got a form of address of the model's choice, not the same in every language (du, vous, tu).
- Chat: no statement became a question and no greeting or sign-off was added; the greeting word was dropped and the
  name kept in 10 results. The one serious error: "Gentile signora Conti, la ringrazio" became "Conti, grazie", losing
  the polite form and the title. Three results that did what the style asks ("Claire, …", "Frau Brunner, …") were sent
  back by the name check, which does not expect a greeting word to go; that is why German and French are at 6 of 7.
- Technical: statements became instructions ("We'd like to order…" became "Order…"), "about 900" became "900 francs",
  and two shared dictations were sent back.
- Times: median 350 to 850 ms, slowest 1.1 s.

## 3. What this means

By the owner's rule on #116 (built when it reaches today's baseline in every language with no serious error found):
precise passes and is built next; chat misses the baseline in German and French because of the name check and has one
serious error; technical misses it in English, changes who does what, and its licence question is still open.
