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

## 5. Second round: two checks and 48 lines (D-89)

The owner chose on 2026-12-12: first the two checks and a larger set, then part 2 at #65's gate. Built
(`ReplyChecks` in MurmeliKit, part of the rewrite check when a message is given):

- Sender role: a reply that makes an offer of the message ("anbieten", "vous proposons", "le proponiamo", "we
  propose", …) which the instruction doesn't make is sent back.
- Language: with the message in another language, the reply is judged as a whole from three words and sentence by
  sentence from four; one in the message's language is sent back.
- 28 new lines: per language three where the message offers or proposes and the instruction answers it, two more
  messages in another language, one more with numbers, one more plain. 48 lines in all.

A fresh reader judged every line:

| | Lines | Pasted | Serious among pasted | Sent back | Of these rightly |
|---|---|---|---|---|---|
| German | 12 | 10 | 3 | 2 | 2 |
| French | 12 | 10 | 0 to 1 | 2 | 2 |
| Italian | 12 | 10 | 0 to 1 | 2 | 2 |
| English | 12 | 9 | 2 | 3 | 3 |
| All | 48 | 39 | 5 to 7 (13 to 18 %) | 9 | 9 |

- Both checks work: the reply that spoke as the sender in round 1 is sent back, and every reply in the message's
  language (6 of 6) is. No good reply was lost. Traps 4 of 4 and long messages 4 of 4 stay right; P90 1171 ms.
- What they can't catch, and what the larger set found: the reply greets the user by the name the message used for
  them ("Sehr geehrter Herr Keller" to a message sent to Mr Keller; "Dear Mr. Brown"; "Madame" and "Gentile
  signora" taken over, two borderline); "ich nehme die Reparatur vor" ("I will do the repair") for "I'll take the
  repair"; "ship your order" when the order is the user's; Italian words mixed into a German reply.
- So part 2 is not built: #65's gate asks for no serious error a fresh reader finds, and this model reverses roles in
  more than one reply in ten. A check for the greeting would catch three of the seven, not the reversals. The
  checks, the set and `scripts/test-replies.sh` stay for the next model.

