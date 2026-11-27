# Decisions

Short records of choices that shape the project, newest last.

## D-1: Parakeet Ultra through FluidAudio as the speech engine
Parakeet models run on the Apple Neural Engine at more than 100× real time, cover 25 European
languages with automatic language detection, and write punctuation and capitalisation. Parakeet
Ultra is a post-training of Parakeet TDT 0.6B v3 that is more accurate in every measured language
at the same speed. FluidAudio ships Core ML conversions and a Swift API, and its package traits
let us drop everything but speech recognition. Alternatives considered: Whisper models (slower for
the same accuracy on this hardware, larger), Apple's on-device speech framework (needs the
language chosen up front, no automatic detection).

## D-2: Batch transcription with a live preview instead of a streaming model
The multilingual streaming models trade accuracy for latency. Because a full pass over a typical
dictation takes a fraction of a second, Murmeli transcribes the whole clip when you stop and, for
the live text, re-transcribes the growing clip about once a second. Calls to the model are
serialised, so the final pass never overlaps a preview pass.

## D-3: Dictionary as a plain text file
Words are boosted acoustically with Parakeet CTC 110M (FluidAudio's vocabulary rescoring), which is
downloaded only when the dictionary has words. The rescoring is tuned for precision: a term must be
spelled at least 70 % like the transcribed word and the acoustic rescue pass is off, because
FluidAudio's recall-oriented defaults replaced clearly spoken words ("geeignet" became "gemerged").
Badly misheard words ("decklouen" for "deployen") are no longer rescued; a replacement rule covers them. Replacement rules run afterwards as whole-word,
case-insensitive text substitutions. A text file is easy to edit, back up and sync, and needs no UI.

## D-4: Paste through the clipboard, then restore it
Pasting works in every app, including web and Electron apps where synthetic typing is slow or
unreliable. The previous clipboard is restored after 0.6 s unless something else was copied in
between, and the entry is marked transient for clipboard managers.

## D-5: Carbon hot keys for combinations, event monitors for single modifier keys
Carbon hot keys need no permission and swallow the key press. Single modifier keys cannot be
registered that way, so they are watched with NSEvent monitors, which need Accessibility access.
The app needs Accessibility anyway to paste.

## D-6: Swift package plus a bundling script, no Xcode project
Keeps the repository small and diffable and lets the app build from the command line.
`scripts/build-app.sh` assembles and signs the bundle.

## D-7: Fillers and self-corrections with rules, not a language model
Filler sounds and self-corrections are removed with token rules (`Disfluencies.swift`) that run in a
few microseconds and behave the same in English, German, French, Italian and Spanish. Fillers are a
closed list of sounds that are not words in any of these languages; corrections need a marker word
between pauses plus a repeated first word or a like-for-like replacement (numbers, names). The rules
prefer leaving a correction in over deleting meant words. A language model (Apple Intelligence on
macOS 26+) would catch more corrections, but adds latency and can rewrite text; it can be added later
as an optional pass behind the same delete-only guarantee.

## D-8: String Catalogs, checked against the compiler's list of strings
User-facing text is localized with String Catalogs (`Resources/*.xcstrings`), compiled into
`.lproj` folders by `scripts/build-app.sh`, so the app needs no resource bundle. Local CI builds with
`-emit-localized-strings`, which lists exactly the keys the code looks up (with their `%@`/`%lld`
placeholders), and `scripts/check-translations.swift` fails on missing, unused or untranslated strings.
The interface language follows macOS; the settings can pin one through the app's own `AppleLanguages`
default, which takes effect after a restart.

## D-9: Statistics as counts in UserDefaults
The statistics keep totals and words per day (about a year) as numbers in `UserDefaults`, never text.
Time saved compares with your own typing speed, set in the statistics. Until you set it, it assumes
40 words per minute: a large typing study (Aalto University, 2018) measured about 52 words per minute
for copying text, and writing your own text is slower.

## D-10: History as a local JSON file with a chosen retention
Recent dictations are kept so text that went to the wrong window can be copied again. The history is
the only place Murmeli stores what you said, so you choose how long it is kept (off, 1, 7 or 30 days,
or until deleted; 7 days by default) and a shorter time deletes older entries at once. It lives in
`~/Library/Application Support/Murmeli/History/History.json`, readable only by you, in a folder left
out of Time Machine so a dictation is really gone once its time is up. Entries are removed when you
dictate, when the setting changes and every five minutes. The menu shows the latest eight; the window
shows all of them with search. Each entry stores the date, the text and the app that was in front.
