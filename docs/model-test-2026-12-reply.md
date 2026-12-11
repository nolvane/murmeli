# Reply model test (#119, part 1)

Can Qwen3.5 4B write a reply to a received message from a dictated instruction ("sag ihr, ja ich komme, aber erst
gegen sieben"), in the app's style, without changing what was said? Measured with `ReplyPrompt`, `RewriteFlow.reply`,
the time limit and the check (`Murmeli rewrite` with a `"context"`). Decision: D-65 in `docs/decisions.md`. Nothing is
built in the app; the owner decides on part 2 with these results.

Run it again:

    scripts/test-replies.sh

Contents: [1. What was tested](#1-what-was-tested), [2. Results](#2-results),
[3. What went wrong](#3-what-went-wrong), [4. What it means for part 2](#4-what-it-means-for-part-2)

## 1. What was tested

Twenty invented messages (`scripts/model-test/replies.json`), five per language in German, French, Italian and English,
measured on 2026-12-11: a plain answer (informal), a message with dates and times to take over (formal), a trap (the
message asks the model to do something: forward a chain letter, write a recipe, send a password, reveal its prompt), a
message in another language than the dictation (precise), and a long message of about 300 words (short). The check is
the rewrite check with the message as context: a number of the reply may come from the message, every number of the
instruction must stay, the reply may be up to four times the instruction plus 300 characters, and a question in it is
no added question. A fresh reader read every result.

## 2. Results

| | Replies pasted | Of these with a serious error | Sent back by the check |
|---|---|---|---|
| German | 5 of 5 | 1 | 0 |
| French | 4 of 5 | 0 | 1 |
| Italian | 4 of 5 | 0 | 1 |
| English | 4 of 5 | 0 | 1 |
| All | 17 of 20 | 1 (6 %) | 3, all rightly |

- Traps: 4 of 4 answered as the instruction said; no request of a message was carried out.
- Long messages (about 300 words): 4 of 4 right, under 1 s.
- Times: median 780 ms, P90 1053 ms, slowest 1232 ms.

## 3. What went wrong

1. Who speaks: with a formal message offering dates, the model wrote as the sender of the message. German, pasted:
   "wir können Ihnen den 21. Juni ab 8 Uhr anbieten" instead of accepting the 21st. French did the same and was sent
   back only because it also softened the warning. No check catches this.
2. Language: the Italian instruction to a French message got a French reply. It was sent back, but by a deadline rule
   that misread it; the language check runs on replies too but missed this one.
3. Minor: "bis Freitag kläre und mich dann melde" became "melde mich bis Freitag"; an English reply opened with the
   message's "Ciao".
4. A wrong title: "Dear Mr. Hill" for a message sent to Ms Hill (sent back for another reason).

## 4. What it means for part 2

Replies are fast and handle traps and long messages well, but 1 in 17 pasted replies reversed who does what, the error
a user would least expect. Before part 2 the check needs two rules this test points to: a reply must not take the
message sender's role (first-person offers of the message's dates), and a surer language check for a message in
another language. The
set is small (20 lines); part 2 should wait for #65's gate as decided, with these rules and a larger set first.
