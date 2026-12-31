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
case-insensitive text substitutions. A text file is easy to edit, back up, sync and export; Settings
→ Dictionary edits the same file (D-18).
→ D-56: snippets (`phrase => text`) are a third kind of line in the same file.

## D-4: Paste through the clipboard, then restore it
Pasting works in every app, including web and Electron apps where synthetic typing is slow or
unreliable. The previous clipboard is restored after 0.6 s unless something else was copied in
between, and the entry is marked transient for clipboard managers.
→ The 0.6 s timer is replaced by D-38: the clipboard comes back once the app has read the paste.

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
as an optional pass behind the same delete-only guarantee. → D-30 adds a local model, but only to
rewrite dictations in apps you choose; fillers and corrections stay with these rules.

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
→ New installations assume 60 (D-20).
→ Words per day are kept for good (D-23).

## D-10: History as a local JSON file with a chosen retention
Recent dictations are kept so text that went to the wrong window can be copied again. The history is
the only place Murmeli stores what you said, so you choose how long it is kept (off, 1, 7 or 30 days,
or until deleted; 7 days by default) and a shorter time deletes older entries at once (since D-152 after asking). It lives in
`~/Library/Application Support/Murmeli/History/History.json`, readable only by you, in a folder left
out of Time Machine so a dictation is really gone once its time is up. Entries are removed when you
dictate, when the setting changes and every five minutes. The menu shows the latest eight; the window
shows all of them with search. Each entry stores the date, the text and the app that was in front.

→ D-42: voice notes are a second place: files in the notes folder you chose, kept until you delete them.

→ D-54: the history window became the History section of the main window.
→ D-55: "Export history…" makes a third, user-made copy outside this rule, on request only.
→ D-85: each entry also stores the app's bundle identifier, for its icon.

## D-11: Spoken languages limit the alphabet, not the language
Parakeet TDT v3 picks the language itself, and FluidAudio's language hint only filters tokens by
alphabet (Latin, Cyrillic, Greek); models that take a language (Canary, Cohere Transcribe) were slower
or did not run on an M1 Pro (D-1). So the list of languages you speak does three honest things: it
passes the shared alphabet to the decoder, it limits the language detection used by the clean-up to
your languages, and it decides Swiss spelling. Text of fewer than four words is too short to detect,
so it counts as the language you use most; Murmeli counts detected languages (numbers only) to know
that. Swiss spelling is a setting of German (standard or Swiss, stored as `de` or `de-CH`) rather than
a second language, because the model cannot hear dialect from Standard German, so both at once would
have no way to choose. It runs before the dictionary so your own rules win.
→ The first choice from the languages of macOS was replaced by D-20 and brought back by D-24.

## D-12: Native design with Liquid Glass and a fallback
The overlay uses Liquid Glass (`glassEffect` in a `GlassEffectContainer`, with `glassEffectID` so the
pill and the live text morph) on macOS 26 and later, and a frosted material on macOS 14 and 15. Status
colour is limited to the round light (red listening, indigo transcribing, green done), as Apple's
guidelines ask for colour on glass to be used sparingly. Settings follow the macOS pattern of toolbar
panes, sized to each pane and titled after it. They started as an `NSTabViewController` with the
toolbar style, but its transition cut the top of a pane off by 39 pt after some switches, jumped by up
to 63 pt on a second click and took up to 0.6 s to settle. Murmeli now shows the panes itself: each
keeps its own height pinned to the top, the window grows or shrinks in one movement paced by the
display (with a timer when the display sleeps), and the panes crossfade on the same clock, so a second
click takes over from where it is. (Replaced by the sidebar window of D-70, #157.) The history window
puts search and the clear button in a real toolbar. `Murmeli demo <state>` shows a state on screen,
because offscreen previews cannot draw glass.

## D-13: Context for very short dictations
Parakeet decides the language from the audio, and one or two words are not enough: in a test with 60
German single words spoken by three macOS voices, 29 came out right ("Nein" became "nine", "Hallo"
"Hello"). Murmeli plays clips under three seconds after a short sentence in your main language and
keeps only the tokens that start after the sentence's last token, falling back to the plain result when
nothing is left. The cut is made there and not at the end of the pause, because the model stamps tokens
up to 0.2 s early: a "Ja" right after the pause was cut off once. A pause of 0.25 s worked better than
0.6 s. With a synthetic German sentence 42 of the 60 words came out right, but 2 of 8 short English
phrases turned German ("got it" became "Gottet"). The shipped sentences are FLEURS test clips (CC BY
4.0, credited in THIRD_PARTY_NOTICES.md), chosen for neutral content and a clear license, because a fixed
clip works from the first dictation and keeps no recording of you; with them 34 of 60 came out right and
all 8 English phrases stayed English. Because of the risk seen in the first test, the context is used
only when the language is a good bet (`SpeechContext`: one spoken language, or one with at least 60 %
of ten or more dictations).

## D-14: Spoken breaks only between pauses
"New paragraph" and "new line" are built in for the five interface languages. They count only when
said on their own, which the model marks with punctuation around them, so the same words inside a
sentence stay text. Automatic paragraphs at long pauses and automatic lists from "first, second" were
left out for now: people pause to think, and an enumeration in an email is not meant as a list.

## D-15: All files in Murmeli's own folder
The speech models, the dictionary and the history are all in `~/Library/Application Support/Murmeli`,
so there is one folder to find, back up or delete. FluidAudio's default is a shared
`Application Support/FluidAudio` folder; Murmeli passes its own `Models` folder instead and, on the
first start of a newer version, moves models from the shared folder there (a rename on the same disk,
nothing is downloaded again). Settings and statistics stay in UserDefaults, where macOS expects them.
→ D-25 lets the dictionary alone move to a folder you choose.

→ D-42: voice notes go to Documents/Murmeli Notes or a folder you choose.

## D-16: Signed disk image, Sparkle updates and an own Homebrew tap
Murmeli ships as a disk image signed with a Developer ID and notarized, because macOS only opens
downloaded apps without a warning when Apple has checked them. It updates itself with Sparkle (MIT),
the usual updater for Mac apps outside the App Store; without it, everyone who downloaded the disk
image would keep their version and its bugs. Only release builds carry Sparkle's public key, so a build
from source never contacts anything, and Sparkle asks before it checks by itself (→ replaced by D-39:
on by default). Updates and the
appcast must carry a valid EdDSA signature (`SUVerifyUpdateBeforeExtraction`, `SURequireSignedFeed`),
because the app has Accessibility access and a forged update could type anywhere. The appcast lives in
each GitHub release (`releases/latest/download/appcast.xml`), so there is no server of our own. A menu
bar app has no window you come back to, so an update found in the background shows up as a menu item
instead of an alert over the app you are using. Homebrew starts with our own tap
(`nolvane/homebrew-tap`), because the main cask repository wants a project with some users first.

## D-17: Outside code, models, data and services
- Compiled in: FluidAudio (Apache License 2.0) and, inside it, fastcluster (BSD 2-Clause) and VBx
  (Apache License 2.0, since D-83, credited since #288). Embedded:
  Sparkle (MIT, with parts under their own permissive licenses). Their license texts ship in `LICENSES/`
  and are named in `THIRD_PARTY_NOTICES.md`, as the licenses ask.
- The speech models (Parakeet Ultra and Parakeet CTC 110M, CC BY 4.0) are downloaded from Hugging Face
  on first use and are not redistributed; the credit CC BY asks for is in `THIRD_PARTY_NOTICES.md`.
  The downloads need no account or key.
- The FLEURS clips in `Resources/Primers` (CC BY 4.0) are redistributed unchanged, with credit.
- Release disk images, the appcast and the update downloads are files of this public repository's
  GitHub releases; the Homebrew cask lives in the public tap. Users need no account for either.
- Apple's notary service checks every release before it is published. It receives the app, nothing
  about users.
- Rewriting by app (D-30): llama.cpp (MIT, release b12992) is embedded as `llama.framework`, its license in
  `LICENSES/`. The model Qwen3.5 4B (Apache 2.0, the 4-bit file of `unsloth/Qwen3.5-4B-GGUF`, Apache 2.0
  as well) is downloaded from Hugging Face only after you turn rewriting on and confirm, and is not
  redistributed; it is credited in `THIRD_PARTY_NOTICES.md`. Read on 2026-12-05: llama.cpp's
  [license at b12992](https://github.com/ggml-org/llama.cpp/blob/b12992/LICENSE) (MIT: the notice ships
  along); [Qwen/Qwen3.5-4B](https://huggingface.co/Qwen/Qwen3.5-4B) and
  [unsloth/Qwen3.5-4B-GGUF](https://huggingface.co/unsloth/Qwen3.5-4B-GGUF), both Apache 2.0 and not gated
  (free use in a free, public app, credit given); Hugging Face's
  [terms of service](https://huggingface.co/terms-of-service) (effective 2022-09-15) leave downloaded
  content to its own license, and the download needs no account, as for the speech models.

## D-18: Editing the dictionary in Settings, line by line
Settings → Dictionary lists the words and the replacement rules and adds, changes and removes them,
but `Dictionary.txt` stays the only storage (D-3). An edit reads the file right before it, changes
only the line of that entry or appends one (`DictionaryFile`), and writes the file back atomically to
the resolved path, so comments, blank lines, line endings and lines written by hand stay, and a
symlinked file stays linked. Regenerating the file from the parsed dictionary would lose all that.
A read-only file is left alone and reported. The pane reloads the file when it appears and when the
settings window becomes key, because the folder watcher misses editors that save in place.
→ D-56: snippets are edited the same way, in a section of their own.
→ D-86: the editing moved to the main window's Dictionary section; it works the same there.

## D-19: The settings window follows you to the current desktop
Murmeli is a menu bar app without a Dock icon or ⌘-Tab entry, so a window left on another desktop
looks closed. Allowing Accessibility activates System Settings, and macOS switches to the desktop
where System Settings has a window. The settings window therefore moves to the active desktop when
shown (`.moveToActiveSpace`), comes to the front even when macOS declines to activate the app, and is
shown again once Accessibility is granted, but only while it is still open. The permissions section
stays in Settings → General with "Allowed" once granted, so you can see that it worked. A full-screen
System Settings is a limit: the window cannot join that desktop and shows on the normal one.
→ D-51: the setup assistant follows the same rules, and also comes back when the microphone is allowed.
→ D-54: the main window follows the same rules.

## D-20: Defaults on a new installation
A new installation starts with no spoken languages, so the speech model detects any language, and with
a typing speed of 60 words per minute. This replaces D-9's 40 words per minute and the first choice
from the languages of macOS (D-11): the macOS languages are not always the ones you dictate in, and 40
made the time saved look larger than it is (the study behind D-9 measured about 52 for copying text;
60 errs on the low side). Swiss spelling stays tied to German (Swiss) in the list, not to the Mac's
region. Version 1.0.0 computed both defaults on every launch and never saved them, so an installation
of 1.0.0 that never set them keeps what it showed (the macOS languages and 40), saved once on the first
launch of the new version; a new installation saves its defaults on the first launch, so its second
launch is not taken for an old one (`SettingDefault`, keyed on `hasLaunchedBefore`).
→ The language part is replaced by D-24: a new installation starts with the languages of macOS again.

## D-21: Capitals at a sentence start and the text before the cursor
The speech model sees only the clip, so it writes a lowercase first word now and then ("so", or after
the context sentence of D-13). Murmeli reads up to three characters before the cursor through
Accessibility and capitalizes the first letter at the start of a field, after . ? ! … or a line break,
and when the app doesn't tell, because a dictation usually starts a sentence (`SentenceStart`). It only
raises a plain lowercase word, never lowers one, and leaves words like "iPhone" or "www.x.ch" alone;
it has its own switch next to the spacing. Electron apps (such as Slack) expose their text only
after `AXManualAccessibility` is set on them, so Murmeli sets it once per app process when the text
can't be read. Where that doesn't help, the last character of Murmeli's own last paste stands for the
text before the cursor (`LastInsertion`), only in the same app and only until you type, click or switch
apps; it is one character in memory, never saved.
→ D-38 adds up to three characters after the cursor, read the same way, for the end of the dictation and a
space after it.

## D-22: The menu bar icon on a fixed canvas, redrawn on display changes
With two displays, the live status item sits in the active display's menu bar and the other menu bar
shows a copy the system draws. In #20 the live icon was cut off at the top and bottom while an external
monitor was active, and the copy was complete; shrinking the symbol (#15) didn't help. The symbol is now
drawn into a fixed canvas of whole points with a point of room above and below, centered on the pixel
grid of whatever it is drawn in (`StatusIconLayout`), and when the item's window changes display, scale
or position, or the displays change, Murmeli sets the icon again and lays the button out again. Each of
these logs the sizes involved (category `statusItem`, numbers only), so the cause shows in the log if it
still happens on a display we can't test here.

→ #40: while the speech model is not ready, the icon keeps the waveform and carries a small badge in its
bottom trailing corner (a download arrow while downloading, three dots while preparing) instead of a
different symbol. SF Symbols has no waveform badge variant within 16 pt, so Murmeli draws the badge
itself into the same canvas, with a gap cut around it; the canvas comes from the waveform alone, so the
badge never makes the icon bigger (`StatusIcon`, `StatusIconLayout.badgeRect`).

While recording (owner's decision, 2026-12-09): the icon stays the waveform and gets a red dot in the badge corner,
instead of turning into a red filled circle. An image with a red part can't be a template image, so the waveform is
then drawn in the opaque text color of the appearance it is drawn in (the menu bar's). The badges grew from 8 to 9 pt.

## D-23: Long-term statistics in their own pane
Settings has a Statistics pane (#23) with the words of a period and a heatmap of the last 53 weeks; the
typing speed and reset moved there from Dictation. Words per day are now kept for good instead of about
a year: one short entry per day with a dictation, about 7 KB a year in `UserDefaults`, still counts only.
The periods roll (the last 7, 30, 90, 182 or 365 days), like the menu's figures (the last 30 days since #69), so a fresh week
never shows a near-zero number; "All time" appears once the data reaches back more than a year and is
the running total, so it also counts days that version 1.x no longer kept per day. A heatmap day's
color is the quarter of the shown active days it falls in, so it scales to your own usage. Neither the
chosen period nor the heatmap is stored. The settings window now stores the last pane by name, since a
new pane shifted the stored index.
→ From 1.1.0 on, dictations per day are counted next to the words (`dictationsByDay`, counts only, #35).
A day shows them only once it was counted in full: on an installation that had statistics before, the
day of the update and older days show words only, so a day never reads "500 words, 1 dictation". Saved
statistics without the new key load unchanged. The heatmap shows the day under the pointer at once in a
line under it instead of a tooltip.
→ D-54: the statistics moved out of Settings into the main window's Statistics section.

## D-24: A new installation starts with the languages of macOS
A new installation takes the languages set in macOS as its spoken languages again, as 1.0.0 did (D-11):
only those the model knows, German as German (Swiss) on a Mac set to Switzerland, and "All languages"
when none of them is supported. Murmeli then keeps to the alphabet of the languages you actually use
without your setting anything, which turned out to be the better start than D-20's empty list. The list
is saved once on the first launch, so afterwards it only changes when you change it, not when the
languages of macOS change. A saved list, also an emptied one, still wins, and an update from 1.0.0 that
never saved one still gets the languages of macOS (`SpeechLanguages.initial`). The typing speed of
60 words per minute from D-20 stays.

## D-25: The dictionary in a folder you choose
Settings → Dictionary can keep `Dictionary.txt` in another folder, for example in iCloud Drive, so
several Macs use the same dictionary; without a choice it stays in Murmeli's folder (D-15). Only the
dictionary moves: the history stays out of iCloud and backups so a dictation is really gone once its
time is up (D-10), and each Mac downloads the models anyway. A folder that already has a dictionary
uses it as it is and this Mac's file stays untouched, so joining needs no merge; an empty folder gets a
copy of this Mac's dictionary. Going back to the default folder copies the shared dictionary over the
local one, so words added while sharing stay; a Mac that joined a folder with its own dictionary then
loses the words it had before, with no backup copy (the owner's decision on #27). The folder is a plain path in
the settings (the app is not sandboxed) and a plain folder, with no iCloud entitlement or API, so no
outside service is added. Reads and writes go through `NSFileCoordinator` so they don't race iCloud's
sync; a file iCloud has not downloaded yet is asked for and loaded on a later reload, never read while
the menu bar waits. A folder that can't be reached keeps the last loaded dictionary (at launch the local
one) and gets no template. The file's date is read from the file a link points to, so a symlinked
dictionary also reloads when its target changes (D-18).
→ D-154: a link is followed in Murmeli's own folder only.
→ D-86: the folder is chosen in Settings → General → Sync between Macs since the dictionary moved to the main window.

## D-26: Check for a microphone before a dictation starts
Before the pill and the start sound, Murmeli asks Core Audio which input it would record from
(`InputDeviceChoice`): the microphone chosen in Settings if it can record, else the system default if it
can, else none, and then it says "No microphone found." on every press instead of starting (#33). Before,
only the audio engine's empty input format said so, which on a Mac without a microphone worked for the
first press only. A device counts when it is alive and has an input channel, virtual ones included: the
owner wants every device that can actually record to work and an error before recording otherwise. A
listed device that still delivers not one sample is caught after the hold ("The microphone sends no
sound") instead of vanishing. Each press logs the device count and the choice (category `audio`, no
names), so a missing microphone shows in the log.

## D-27: Words on screen boost one dictation (beta, off by default)
With "Use words on screen" on (Settings → Dictionary, marked beta, off by default also after an update:
owner's decision on #37), a dictation reads the windows on screen through Accessibility from the key press
on, on a background queue, and boosts their special words for that dictation only. Until #104 only the
focused window of the front app was read; since then the other visible windows are read too (owner's
decision on #104: words are taken from the whole screen).
→ D-86: the switch is in Settings → Dictation → Words.

- **Reading**: breadth-first over the window's elements (values, titles, descriptions), within 0.3 s,
  1500 elements and 100,000 characters, 0.05 s per element. Secure text fields and everything inside them
  are skipped and their value is never asked for; nothing is read while a secure field has the focus, or
  in Murmeli, Passwords, Keychain Access, 1Password, Bitwarden or KeePassXC. A revealed password in any other
  app is plain text and could be read; strings shaped like keys are never picked (below). Electron apps are asked to expose their
  text, as for pasting (D-21).
- **Other windows** (#104): after the focused window, the other windows you can see, front to back: every
  app's, the front app's other windows included, on every display of the current desktop. Which windows
  comes from the window server's on-screen list (process, layer, opacity and frame, given without Screen
  Recording, so no new permission), matched to each app's Accessibility windows by frame: normal windows
  (layer 0) only, not minimized, at least 50 points wide and high, and not covered completely by normal
  windows in front of them (checked on a grid of points; system overlays such as the Dock's span the whole
  screen and hide nothing). Never Murmeli or the password apps above, and nothing at all while a secure
  field has the focus or a password app is in front; secure fields are skipped in every window. All other
  windows share one more budget of 0.3 s, 1500 elements and 100,000 characters, each app's Accessibility
  calls included. Electron apps among them are asked to expose their text too, which they keep doing until
  they quit (a little CPU in those apps).
- **Ranking and speed** (#104): the focused window's words come first and fill the 100 before any other
  window's. A booster with the focused window's words is delivered as soon as it is ready, as before #104;
  one with every window replaces it when it is ready before the key is let go, so a short dictation keeps
  what worked before and none is slower.
- **Which words** (`ScreenVocabulary`, owner's decision A: only words that look special, at most 100): a
  capital inside, letters and digits, all capitals that are not an ordinary word, or a capitalized word the
  spell checker does not know in the spoken languages (Swiss "ss" counts as known when the "ß" form is).
  A capitalized word the spell checker knows counts only when macOS's name tagger marks it as a name and it
  is neither a known word in small letters nor a known German noun (the tagger also marks "Frau" or
  "Firma" next to a name). "Accents" from decision A is read as an accented capitalized unknown word
  (`Brönnimann`); accented everyday words (`für`, `café`) are not taken. Strings shaped like keys, tokens,
  IBANs or order numbers (over 24 characters, more than 4 digits, no vowel, random mixes) never are.
  A capitalized known word directly followed, with spaces only, by a version number of up to three digits
  and dot parts ("Haiku 5.5", "Windows 11"; not an order number like "4711-0815") counts too (owner's
  decision B on #104), German nouns included, since "Haiku" is one; a page reference ("Seite 5") can be
  taken, and the known-word undo below keeps it from replacing a clearly spoken word.
  Ordered by kind (capital inside or all capitals, then names, then versioned words, then letters with
  digits, since calendars and tables are full of `10am`), then frequency.
- **Boosting**: a second `VocabularyBoostingSession` with the dictionary and the screen words, built
  while you speak with the same config and thresholds (D-3); screen words get their own floor of 0.75.
  FluidAudio's size-based thresholds do not apply, since Murmeli sets the floor itself. The result is
  tagged with its dictation and used only if it is ready when you let go; otherwise the dictionary
  booster is used, so the result is never delayed.
- **Known words stay**: similar names on screen replaced clearly spoken words in every language tested
  ("Friday" → "Fraiday", "table" → "Tablo", "mesa" → "Mesax"), and no similarity floor separates them from
  real corrections ("Quervex" → "Quorvex" is as alike). So a replacement by a screen word is undone when
  every word it replaced is known to the spell checker; misheard names are rarely real words. A misheard
  name that is a real word in a spoken language (Italian "bella" for a product named "Bella") is therefore not
  corrected; that is the price of never swapping a correct word. Dictionary replacements are untouched.
- **Cost**, measured on 2026-12-04 on the owner's Mac with `Murmeli transcribe --screen-words` on a
  5.4-second clip (5 runs): without boosting 32 ms after letting go, dictionary boosting 52 ms, with 50
  screen words 55 ms, with 200 words 64 ms; building the booster takes 11 ms for 50 and 30 ms for 200
  words, while you speak. Picking the words from a mail-sized text takes 12 to 20 ms. The walk time in
  real apps needs Accessibility for the build and was not measured here; each dictation logs it
  (elements, characters, milliseconds), and the 0.3 s limit bounds it.
- **Keyword model**: with the setting on it is loaded once in the background even with an empty
  dictionary, by one shared task (no double download).
- **Privacy**: the text and the words stay in memory for one dictation and are never logged (counts and
  milliseconds only), written or sent. FluidAudio logs vocabulary terms and replacements below error
  level, so Murmeli keeps its log at error level. Transcripts go to the history and statistics as before.
- **Tests**: unit tests for the word choice, the policy, the dictation tagging and undoing known words;
  `test-transcription.sh` checks names corrected from a screen text and ordinary words kept in English,
  German, French, Italian and Spanish (new voice Mónica); `demo check` walks a test window with a password
  field when the build has Accessibility (the end-to-end setup of #45), else it says it skipped; since #104
  also a second window (read) and a minimized one (not read), with the window you dictate into left out.
  `test-transcription.sh` adds a versioned name (Italian) and a name only in another window's text (English),
  both checked to go wrong without the screen text.

Words from corrections (D-41) read the field you dictate into under the same exclusions.

## D-28: The end-to-end dictation test drives a test build from outside
`scripts/test-dictation.sh` (Local CI's release stage, owner's decision on #39) starts the real app as a
user would and checks the whole flow: shortcut, recording, transcription, paste into another app (#45).

- **Test build**: `TEST_HOOKS=1 scripts/build-app.sh` compiles `MURMELI_TEST_HOOKS` into
  `build/test/Murmeli.app` in its own scratch path, with the bundle identifier
  `io.github.nolvane.murmeli.test` and the name "Murmeli Test", so its Accessibility grant and its
  settings never touch an installed copy. It refuses `RELEASE=1` and an ad hoc signature (macOS would
  forget the grant on every rebuild). The release stage checks that the marker of the hooks is in the
  test build and not in `build/Murmeli.app`; the merge stage compiles the test build so the hooks cannot
  break unnoticed.
- **Test session** (`--test-session <folder>`, test builds only): throwaway settings, an in-memory history,
  a dictionary in the folder, English, test shortcuts unlike the defaults (right Control; Control-Option-
  Shift-F19), no Settings window, the microphone permission and device check (D-26) skipped, and the clip
  `clip.aiff` played in real time instead of the microphone (`FileAudioSource` behind `AudioCapturing`).
  Each step goes to `steps.log` (no dictated text); the harness waits on those lines with time limits and
  names the step that failed.
- **From outside, not XCUITest** (no Xcode project, D-6): a compiled helper posts the shortcuts as key
  events (right Control as `flagsChanged` with its device bit), keeps the owner's clipboard and checks the
  restore after the paste (D-4); a small window with one text field is the other app. The key events come
  from "Murmeli Test Keys.app", that helper built and signed like the test build and launched with `open`:
  macOS grants posting keys to the app that launched a process, and the versioned bundle an agent runs in
  changes with every update, so its grant would not last; the key app's grant lasts like the test build's.
- **The owner's data**: the settings that matter (shortcuts, languages, retention, dictionary folder,
  statistics, language use) and the History files are compared by checksum before and after, not the
  whole settings file, which a running installed copy may write on its own; the owner's dictionary file
  too. That the installed copy keeps its Accessibility grant follows from the separate bundle identifier,
  and that it does not dictate along from the check, before any key is sent, that it uses neither test
  shortcut.
- **Needs** an unlocked screen and a one-time Accessibility grant for the test build and for the app that
  runs Local CI (`docs/releasing.md`); without them it fails at once with what to fix. The first start of a
  new test build prepares the model for about a minute.
- **More checks** share one harness and the test session's options of D-43 (#93).

## D-29: Rewriting by app: the model test (phase 1 of #38)
Rewriting dictations per app (#38) needs a local language model. Three models whose official model cards
say Apache 2.0, which allows a free, publicly distributed app, were tested at 4-bit with llama.cpp on
24 invented dictations in four languages and three styles (`scripts/model-test/`, report in
`docs/model-test-2026-12.md`, measured on a recent Apple Silicon Mac, not yet on an M1 Pro):
[Qwen3.5 2B](https://huggingface.co/Qwen/Qwen3.5-2B),
[Qwen3.5 4B](https://huggingface.co/Qwen/Qwen3.5-4B) and
[Ministral 3 3B](https://huggingface.co/mistralai/Ministral-3-3B-Instruct-2512).

- **Quality**: Qwen3.5 4B kept facts and language best (about 5 serious errors in 72 rewrites, against
  about 13 for the 2B and about 30 for Ministral, which both invent facts and answer questions).
- **Speed and size** on that Mac: 2B 0.4 s per rewrite, 1.3 GB download, 1.5 GB memory with the
  model; 4B 0.8 s, 2.7 GB, 3.0 GB; Ministral 0.8 s (up to 5.5 s), 2.2 GB, 2.6 GB.
- **Prompt**: the dictation's language is named in the prompt (Murmeli recognizes it from the transcript);
  only listing the languages made every model switch language far more often. Thinking mode is off.
  A guided prompt (the dictation in tags and declared not addressed to the model, facts kept exactly,
  nothing added, three worked examples in the dictation's language and style) cut serious errors to
  4 to 6 for the 4B, 3 to 4 for the 2B (which then leaves 47 of 72 texts unchanged) and 14 to 17 for
  Ministral.
  Phase 2 starts from the guided prompt.
- **Check after rewriting**: no prompt made a model both rewrite boldly and never change a fact, so the
  app checks the result (numbers, names, dates and language kept, not much longer, no refusal) and pastes
  the original when it fails.
- **Runtime**: llama.cpp (MIT), through its prebuilt XCFramework as a binary target: it builds with
  `swift build` as D-6 requires; `llama.framework` is embedded and signed by `build-app.sh` like Sparkle.
  MLX for Swift needs Xcode's separately downloaded Metal Toolchain to build its shaders and a bundled
  shader library, so it is not used.
- **Swiss spelling** runs again on the rewritten text: the models write "ß".
- **Model choice**: Qwen3.5 4B, the owner's decision on #38 after both rounds (→ D-30). The script is still
  to be rerun on an M1 Pro; the time limit in D-30 is set from this Mac until then.

## D-30: Rewriting by app with Qwen3.5 4B and llama.cpp (#38)
With "Rewrite by app" on (Settings → Rewriting, beta, off by default also after an update: owner's
decision on #38), a dictation into an app with a rule is rewritten formal, informal or short before it
is pasted. Only these three tested styles; free instructions wait for their own test (owner's decision).

- **Model and runtime**: Qwen3.5 4B at 4 bit (D-29, owner's choice), the exact file of the model test,
  pinned to one commit of `unsloth/Qwen3.5-4B-GGUF` with its size and SHA-256 (`ModelFile.rewriting`),
  run with llama.cpp's prebuilt framework (D-29). Not Apple's Foundation Models: the issue rules them out,
  and they need macOS 26 and Apple Intelligence. Not `llama-server` as a child process: a second
  executable and a local port for nothing the framework can't do in the process.
- **Download**: only from the confirmation after turning it on, into `Models` (D-15), as `.partial`,
  checked against size and SHA-256, then moved into place; at launch only the size is checked.
- **Prompt**: the guided prompt of D-29 in Qwen's ChatML with thinking off, exactly as llama.cpp renders
  the model's template (`RewritePrompt`; tests keep the rules, style texts and examples equal to the model
  test's). Greedy, as tested. Only German, French, Italian and English, the languages with worked examples.
  Since #57 the rules also ask to keep every warning and condition, the formal style to use the polite
  form in every pronoun and verb, the short style to keep the form of address and never to turn a question
  into an instruction, and every short example keeps a question a question (D-32).
  Since #58 the rules also ask to keep every deadline, the person something is for, and who does what (a
  proposal by the writer stays one); the formal style turns a familiar form into the polite one and leaves
  pronouns for other people as dictated; the short style must be shorter but keeps the greeting's name and
  every fact down to small words ("about", "also", "already"), and its third worked example in each
  language actually shortens; the first English example holds a proposal
  by the writer ("Let's").
- **Fixed part cached**: Qwen3.5 is a hybrid model (3 of 4 layers recurrent), whose state can't be cut
  back to a prefix, so the state right after the rules and examples is saved and restored when the next
  prompt has the same fixed part. At the key press in an app with a rule, the model loads and processes
  the fixed part for the rule's style and your most used language while you speak. Measured on this
  Mac: 1.37 s → 0.95 s for the same dictation. The first use after an update also compiles the GPU
  shaders (about 4 s once), which this warm-up hides behind speaking.
- **Check after rewriting** (`RewriteCheck`): the dictation is pasted as it was when the result is empty,
  wrapped (thinking, tags, Markdown, quotes), refuses, has a number missing or new (thousands separators
  ignored), misses a name (the name tagger, plus capitalized words inside a sentence the spell checker
  does not know), is in another language (4 words or more), is more than 1.5 times as long plus 20
  characters, or lost the question mark, or (#70, informal and short only) has a question mark the dictation had not. Since #57 also when it has fewer conditions ("only if", "unless",
  "à condition que", "a meno che" and others) or fewer warnings ("Achtung", "careful", "attenzione" and
  others) than the dictation, in every style; another phrase of the same list may take one's place, and
  plain "if", "wenn", "si" and "se" are left out because they start indirect questions. Since #58 also when it has
  fewer deadline words ("bis", "spätestens", "before", "until", "avant", "d'ici", "entro", "fino a" and
  others, with the articulated forms "fino al", "prima del", "jusqu'au"), not counting a farewell ("Bis morgen!", a sentence of its own after a word's full stop, "!" or
  "?"), "bis zu" or "prima di tutto"; a hyphen joins words
  ("avant-hier" is not "avant"). Plain English "by" is not checked, and a deadline word used otherwise
  ("von 8 bis 10", the verb "entro") and reworded away is sent back, a false alarm. Recipients, who acts and
  the gender of a pronoun have no cheap check: the prompt and the fresh reading are their only guard, a
  known gap. So is a deadline written as a farewell-like sentence of its own ("Bis Freitag um 12."). Numbers as words are not checked ("halb zehn" → "gegen zehn Uhr"
  passed in the model test): a known gap. Dropped greeting names in short rewrites are sent back too, a
  false alarm that only costs the rewrite.
- **Time limit**: 4 s plus 25 ms per word, at most 12 s, waiting for the model included; at most twice the
  dictation's tokens plus 32. A stop flag (time limit, screen lock) is checked after every token and
  between prompt chunks of 256 tokens (llama.cpp's abort callback only works on the CPU), and the result
  never waits for the model to stop. While a dictation is rewritten the shortcuts wait, as during
  transcription, at most for the time limit.
- **When it runs**: the rule of the front app at the key press, only if the same app is in front after the
  transcript and still after the rewrite, no password field has the focus, and the language has examples
  (`RewriteDecision`). Without Accessibility nothing is rewritten; a focus an app doesn't report counts
  as not secure, since macOS's own password fields (used by browsers too) always report themselves and
  many apps report no focus at all. Never in Murmeli or the password apps of D-27. Apps without a rule take the path
  of before, with no model call.
- **Memory**: about 3 GB while loaded; unloaded after 10 minutes without a rewrite, when turned off, and
  before the app quits (llama.cpp stops the process at exit while a model is loaded; only quitting waits
  for it). Settings says so on
  every Mac (#55) and warns on Macs with less than 16 GB. Since #81 it also says that a rewrite adds about
  a second and that the first after 10 minutes without one can take longer, while the model loads again.
- **Privacy**: no dictated or rewritten text is logged (lengths, milliseconds and the reason only);
  llama.cpp's own log is off. Statistics count the dictated words, the history keeps what was pasted.
- **Overlay**: a rewriting state flows on from transcribing: a pink light with a wand, two waves weaving
  with drifting colours, the style's name, and a band of colour sweeping over the transcript (shown only
  with live preview on). Still with Reduce Motion.
- **Measured** with `scripts/test-rewriting.sh` (Local CI merge) on 2026-12-04 on this Mac: the model
  test's 72 rewrites grouped by language and style as in use, 65 pasted rewritten and 7 sent back by the
  check, median 0.69 s, slowest 1.60 s (0.93 s and 1.83 s when every rewrite computes the fixed part).
  Four results computed afresh match those from a restored state.
  The script fails when a language gets fewer than 12 of 18 through or a sent-back result is not the
  dictation. Not yet measured on an M1 Pro. On 2026-12-05 (#57), with seven dictations per language (one
  with a warning and a condition): 70 of 84 with the old prompt and the new check, 78 of 84 with the new
  rules, median 0.83 s (D-32).
  On 2026-12-05 (#58): 77 of 84 with the deadline check and the old prompt, 81 of 84 with the new rules.
  A version that shortened more often (8 of 28 short results unchanged) dropped small facts ("about ten
  minutes", "j'ai fini", "anche domani"); the rules that keep them leave 12 of 28 short results word for
  word the dictation (9 before), which pastes what was dictated. Correct beats shorter: shortening more
  without losing a fact is left to a follow-up.
  On 2026-12-06 (#70), the follow-up: five prompt versions (a fourth worked example per language with an
  instruction and a deadline, a short style that asks to cut more, to join sentences or to drop softeners,
  the form of address "in every pronoun and verb") left 7 to 14 of 28 short results unchanged; every version
  that shortened more dropped a fact again ("halb zehn" → "zehn", "ohne mich", "schon", "ancora",
  "anche domani"), and none kept "tu pensa" (it-1-short). So the short style stays as it was and #70
  ships only what holds: the informal style keeps a request a request (no added question mark), the check
  sends back an informal or short result that asks where the dictation asked nothing (`questionAdded`;
  formal may turn a request into a polite question), and a comma inside a condition ("aber nur, wenn") no
  longer counts as a lost condition. 82 of 84 rewritten, median 0.80 s, slowest 1.32 s, as before (the first rewrite without a warm fixed part
  was not measured again); 12 of
  28 short results unchanged. de-7-short (impersonal instead of "du") and it-1-short ("tu pensi") remain
  known errors. The new informal line also made two English informal results more casual ("Know if …?",
  the form of the worked example, and "running about ten minutes late"); no fact changed.

→ D-52: a translate shortcut of its own translates a dictation into English, with the Apple Translation framework.
## D-31: The overlay keeps moving after you let go (#56)
In 1.1.0 (44) the pill stuttered after the release. The causes found in the code, all on the main thread,
which also draws the pill: stopping the microphone before the pill changed, the wave switching from voice
bars to the running wave in one frame, and before the checkmark the paste's Accessibility lookups (each up
to 0.1 s while the other app answers) and the statistics and history being written.
- The pill shows "transcribing" before the microphone stops; the stop sound stays after the stop, so it
  never lands in the recording.
- The wave, its colours and its opacity blend from one phase into the next over 0.3 s (`OverlayBlend`),
  not with Reduce Motion, where the wave stands still.
- The paste reads the focused field off the main thread (only plain values come back), then pastes on the
  main thread in the same order as before; the checkmark shows before the statistics and history are
  written. The context clips of short dictations are read and resampled off the main thread.
- While rewriting the pill redraws at 60 Hz, as the slow waves need no more and the model uses the GPU.
- The panel is put away once the collapse spring has come to rest (its settling time, about 0.85 s),
  not after a fixed 0.4 s.
- The app times what it does on the main thread at the release, the paste and the bookkeeping after it
  (milliseconds only, logged at debug level). `scripts/test-dictation.sh` fails when one takes longer than
  50 ms, three frames at 60 Hz. It plays a file with rewriting off, so the real microphone's stop and the
  rewriting phase are covered by the changes above, not by this number. Whether it feels smooth is judged
  on a test build.

## D-32: Rewriting prompts may only get better (#57)
The owner wants every change to the style prompts to be measured, and never merged when the result gets
worse. `scripts/model-test/baseline.json` records, per language and style, how many of the test dictations
were rewritten and how many the check sent back, and every result. `scripts/test-rewriting.sh` (Local CI
merge) fails when a language and style rewrites fewer or sends more back than recorded, and prints every
result that differs, so a fresh reader can read them for a changed fact, a lost warning, number or
condition, or a wrong form of address before the merge (CLAUDE.md). It compares counts, not each line:
greedy decoding gives the same text on one Mac, but another Mac or llama.cpp version may change a word,
which alone should not fail. A line that ran out of time runs once more before it counts. `--record`
writes a new baseline only when nothing got worse. The first baseline was recorded with the new check and
dictations and the old prompt (70 of 84). A first version of the new rules reached 79 of 84, but the
fresh reader found two serious errors in Italian (formal kept "tu", short turned a question into an
instruction); the final rules fix both and reach 78 of 84, at least as many per language and style as the
old prompt. The owner approved recording that baseline in place of the 79 (2026-12-05). For #58 the
owner approved the same path: a baseline with the deadline check and the old prompt (77 of 84), then the new
rules held against it (81 of 84). The script also prints how many results are the dictation unchanged and
how many short results changed without getting shorter, so the short style can be compared between runs.

## D-33: Notarization credentials live in an own keychain, and the release script says why they fail (#62)
`notarytool store-credentials` saves a profile in the keychain `notarytool` picks by itself (the data
protection keychain, which the `security` tool cannot see). Profiles reported as lost there stopped the
1.1.0 test build several times, and the release script reported every failure of `notarytool history` as
"no credentials", so a password Apple rejects (HTTP 401), a locked keychain and a network error looked
like a lost profile. The script now tells these apart (`scripts/notary.sh`, tested against a fake
`notarytool` by `scripts/test-notary.sh`), and `NOTARY_KEYCHAIN` points every `notarytool` call at a
keychain file made for the profile (`docs/releasing.md`). That keychain has a password and no automatic
lock: an empty password would let any process of the user read the Apple Account's app-specific password
without a prompt, and the owner unlocks it once per login (the script says how when it is locked). Without
`NOTARY_KEYCHAIN` nothing changes. Not decided here: why the profiles disappeared (no cause was found in
the repository), and an App Store Connect API key in place of the app-specific password.

## D-34: Time saved and speed per period in the Statistics pane
The Statistics pane shows four figures for the chosen period, as the menu bar menu does for the last 30 days (#69; all time before):
words, time saved, words per minute and days with dictation. Speaking seconds are now kept per day
(`speakingSecondsByDay`, one number per day with a dictation, counts only). Days recorded before that
have words but no seconds, so their speaking time is estimated at the overall average speed
(`totalSpeakingSeconds / totalWords`); a period that reaches back before the update is therefore an
estimate, and "All time" uses the running totals as before. Days with dictation instead of dictations per
period, because dictations per day are only counted from 1.1.0 on and would be too low for older periods.
The day of the update also holds words from before it, so it is estimated as a whole; counted seconds
hold from the next day on, or from the first day if counting began with the first dictation. "Days with
dictation" for All time counts the days kept per day, so on an installation from 1.0.0 it can miss days
that version no longer kept, while the words of All time are the running total.
Saved statistics without the new key load unchanged.

Above the periods (#67): "Day N with Murmeli" since the first day, the current days in a row and the
longest run, all computed from the days with words, so nothing new is stored. The first day is `since`, or
the earliest day with words when that is earlier (statistics saved before `since` existed); "All time"
appears from that day on. These replace the old "Since <date>" line under the figures, which repeated the
same date. A reset clears them with everything else, and its confirmation lists what it clears; the typing
speed stays.

## D-35: Info buttons explain the settings with the most behind them (#66) → D-111: info buttons on every page
Five settings get an info button (ⓘ) whose popover says in a few sentences what happens, with "Learn
more" opening their section of the README on GitHub: Words and names, Use words on screen, Rewrite by app,
Languages you speak and Remove filler words and self-corrections (a sixth, Add words from my corrections,
came with D-41). The owner asked for an explanation on
every setting with a lot of function; these five do work you can't see (extra models, reading the screen,
a language model, rules that delete words). Keep dictations and the update check already say everything
in the footnote under them, so a button there would repeat it. The texts are written from the README,
D-27 and D-30, translated with the app's strings, and shown from the app (no network); only "Learn more"
opens the browser, as "How Murmeli works" does. `HelpTopic` (MurmeliKit) holds each topic's README anchor,
and a test checks every anchor has a heading. `demo check` checks that each pane shows its buttons and that
a click opens the explanation and a second one closes it, in five languages; `render-previews` renders each
explanation, since popovers don't render off screen.

## D-36: README pictures come from the app, the Rewriting picture keeps Apple's app icons (#68)
The pictures of the Statistics, Rewriting and Dictionary panes are `render-previews` output (English, US
locale, twice the pixels), so they need no screen capture and show only sample data; the Dictionary
picture stops above the dictionary file section, whose sample status and temporary folder would mislead.
The overlay can't render off screen (its glass needs the window server), so it is captured with
`screencapture` while `Murmeli demo listening --backdrop` draws a plain gradient right behind it; this
Mac's display is not Retina, so that picture is 640 by 180 pixels. The Rewriting picture lists Mail,
Messages and Notes with their icons, on the owner's decision (2026-12-06): Apple's trademark guidelines
(apple.com/legal/intellectual-property/guidelinesfor3rdparties.html, read 2026-12-06) restrict Apple's
graphic symbols on websites without a license and don't say whether a screenshot of an app's own window in
a README counts; the owner accepted that risk as small and reversible (the picture is swapped if Apple
asks). This is a reading, not legal advice.

## D-37: The microphone listens 0.25 s after the release; muting while dictating is opt-in (#74)
After the release (push to talk, or the second press hands-free) the microphone records 0.25 s more
(`DictationController.releaseTail`), so a last word still being spoken isn't cut. The pill shows
"transcribing" at once (D-31), Esc still cancels during the tail, and the stop sound plays after it, so it
is not in the recording. The minimum hold and words per minute are measured up to the release; a lost
microphone or the 10-minute limit ends without a tail. 0.25 s covers the end of a word that people let go
on (the end-to-end test lets go 0.2 s before its clip ends) and keeps the text at most about 0.3 s later.
"Mute sound while dictating" (Settings → Dictation, off by default, owner's decision 2026-12-06; on by default since D-49) uses Core
Audio's mute switch of the default output, never the volume: a switch is undone exactly, a volume change
would fight the user's own. It mutes after the start sound has played and unmutes before the stop sound, on
cancel, screen lock, sleep, quit and at the next start after a crash; a dictation that goes on after
sleep stays unmuted. Murmeli only undoes its own mute
(`MuteRule`, MurmeliKit): an output muted before stays muted, one the user unmuted meanwhile is left alone,
and only the device it muted is unmuted, even after a switch to headphones. The muted device's UID is
saved before muting so a crash can be undone. Outputs without a settable mute switch are left alone.

## D-38: The clipboard comes back once the app read the paste; a paste nothing took is noticed; the text after the cursor counts (#75)
The dictation goes on the clipboard as a lazy item (`NSPasteboardItem` with a data provider): macOS asks
Murmeli for the text when an app reads it, and that request is the sign the paste arrived. The previous
clipboard comes back 0.2 s after that read (browsers read in steps), never on a fixed timer, so a slow app
gets the dictation and never the old contents. When nothing reads it within 3 s (owner's decision), the
dictation stays on the clipboard as plain text, nothing is restored and the pill says "Not pasted. Press ⌘V
to paste"; when something else was copied meanwhile, that stays and the pill says nothing. The decision is
`PasteWatch` (MurmeliKit). The wait never holds the main thread (D-31); a new recording or paste ends a
pending wait without a late pill message, a second paste puts the original back first, and quitting keeps
the dictation as plain text. The entry is written for this Mac only (`currentHostOnly`), so Universal
Clipboard never reads it first. Known limit: any process that reads the clipboard data before the target
app (a clipboard manager that ignores the transient mark, an app that reads on every clipboard change)
counts as the paste; the restore then follows its read, at worst about as early as the old timer.
Murmeli also reads up to three characters after the cursor (or after the selection a paste replaces) in
the same Accessibility read as D-21, for that paste only, never stored or logged. Under "Add a space when
continuing a sentence" (`SentenceFit`, MurmeliKit): a space after the dictation when a word follows, its
final "." dropped before lowercase text, its final ". , ; :" dropped before punctuation. "?", "!", "…" and
the period of an abbreviation, initial or number ("z.B.", "Dr.", "J.", "3.") stay, and a capital is never
lowered (owner's decision). Apps that don't expose their text behave as before.

## D-39: The daily update check is on by default (#82)
The owner wants "Check for updates automatically" on by default (2026-12-06), so fixes reach everyone,
not only those who answered Sparkle's question on the second launch. `Resources/Info.plist` sets
`SUEnableAutomaticChecks` to true, which is how Sparkle documents initial defaults; Sparkle then never asks.
A value saved in the user defaults wins, so anyone who answered the question in 1.0.0 or 1.1.0, or changed
the box in About, keeps that choice; someone who launched only once and was never asked switches to the
daily check. Updates still wait for the user (`SUAutomaticallyUpdate` stays unset), builds from source and
the test build still never check (no `SUPublicEDKey`), and GitHub still sees only the IP address and the
version. SECURITY.md, the README and CLAUDE.md say so. Whether a check on by default needs consent first
under Swiss or EU data protection law is a question for a professional, not answered here.

## D-40: Rewriting rules for websites, by host, in browsers only (#79) → D-123: their icons
Rules can name a website as well as an app. A website rule is a host (lowercase, without `www.`, an
international name in its ASCII form); it covers its subdomains and the most specific rule wins (owner's
decision 2026-12-06), so "google.com" and "mail.google.com" can differ. In a browser, the rule for the page
wins over the browser's app rule; without one the app rule applies as before. "Browser" means an app macOS
opens web links with (`urlsForApplications(toOpen:)`), so an app that only shows a website (Slack, Electron)
keeps its app rule. Murmeli reads the page only when rewriting is on, the model is ready and a website rule
exists, never in Murmeli or the password apps of D-27: off the main thread (D-31), from the focused field up
to the outermost `AXWebArea` (a field in an embedded frame counts for the page you see), whose `AXURL`
gives the host; only http and https count, and only the host leaves the reader. Chromium browsers are asked
for their page (`AXManualAccessibility`) at the key press; Brave 158 refuses that, builds no page for
Accessibility and reports no focus, so when no focus is reported the host comes from the address bar of the
front window (the text field with the shortcut ⌘L, Chromium shows the address there without its scheme),
never while that field has the focus, searched for at most 0.3 s and 400 elements (checked in Safari and
Brave with the test build's `--test-page-host` probe). The host is compared again after the transcript
and after the rewrite: another tab or website pastes the dictation as dictated, like another app (D-30). The
address is held for that dictation only and never stored, logged or sent; logs say "Website rule" or the
skip reason. Where a browser doesn't tell the address (focus in the address bar), the app rule applies, and
a page that can't be read after the key press doesn't count as another website. The page walk stops after
0.5 s. Known limits: an app that registers for web links but is no browser counts as one, which matters only
if it also shows a web page with an http address; the list of browsers is read once per launch.

## D-41: Words from corrections: a word corrected twice goes into the dictionary (#77) → D-90: on by default
With "Add words from my corrections" on (Settings → Dictionary, off by default; no longer a beta, D-49), a word or short
name you correct by hand right after a dictation is added to the dictionary the second time the same
correction is seen, marked with ✨ and removable with one click (owner's decisions 2026-12-06: automatic
instead of a suggestion to accept, a file for the pairs because corrections come on different days and
a restart would clear memory, a line in the menu, watched until you leave the field or the app, at most
60 s, beta). What is read: when a dictation is pasted into a field that takes text, not a secure field,
not in Murmeli or the password apps of D-27, up to 1,500 characters on each side of the cursor
(`kAXStringForRangeParameterizedAttribute`, never the whole document), in the same detached read as the
paste's target (D-31). After the paste arrived (D-38), a detached watch checks once a second whether the
field still has the focus and its app is in front, and ends when not, after 60 s, or when the next
recording starts; then it reads the same stretch once more. A field that lost most of the dictation (a
chat app sent and emptied it) ends the watch without a result. How a pair is chosen
(`CorrectionDetector`, MurmeliKit): the words of the two stretches are compared (longest common
subsequence); exactly one changed stretch may touch the dictation, lie inside it and replace one to three
words by one to three; changes outside the dictation (typing on, an edit elsewhere) are ignored, an
insertion or deletion inside it means no correction; the dictation must have at least two words (a single
word has no context); the spellings must be at least 50 % alike (Murmeli's own edit distance over the
longer length, folded case and accents, spaces removed; not FluidAudio's measure of D-3), not differ only
by case, accents, punctuation or an added ending, and the wrong words must be in the transcript before
rewriting (so a word only rewriting changed doesn't count); key-shaped strings never count. What is kept
(`CorrectionLearning`, `Corrections.json` in Murmeli's folder): pairs seen once with their count and date,
right spellings you removed with the date, both deleted after 30 days, and the added entries as their AI
mark (the entry itself, no wrong side, no date); never any other text. A right spelling whose words are
all known to the spell checker in a spoken language is never added; neither is one already in the
dictionary, or one removed in the last 30 days. The entry is a word when the spellings are at least 70 %
alike or the wrong side is an ordinary word (so an ordinary word is never replaced everywhere), else a
replacement; it is written through `DictionaryStore.add` (D-18), after the dictation in progress ends, and a
failed write keeps the pair counted to try again. Spell checks run on `ScreenWords.queue`. Logs say only
counts and "Word added from corrections". Turning it off forgets the pairs seen once and keeps the added
words. Known limits: apps that don't report their field's text through Accessibility (some Electron apps)
learn nothing; a correction combined with another change inside the same dictation is missed; an edit
before the read stretch that shifts it hides a correction.
→ D-86: the switch is in Settings → Dictation → Words; the marks are in the main window's Dictionary.

## D-42: Voice notes: a fourth shortcut saves what you say as a Markdown file (#85) → D-92: ⌥⇧N by default in a new installation
A shortcut for voice notes (Settings → Dictation, off until you set it, ⌥⇧N suggested; a combination or a single
modifier key like the other shortcuts, checked against all of them) starts a note in any app, also with no text
field; pressing it again, or hands-free's shortcut, saves it; Esc or a screen lock drops it. The note runs the
dictation's recording and clean-up (dictionary, fillers and self-corrections, Swiss spelling, line-break
commands, words on screen) but is never pasted: no clipboard, no history, never "Paste last dictation"; the
statistics count it (owner's decision 2026-12-06). No app or website rule applies to a note. The file goes to
`Documents/Murmeli Notes` (owner's decision: notes work from the first press; with iCloud's Desktop & Documents
Folders on they sync like everything in Documents, and Time Machine backs them up), or a folder you
choose (`notesFolder`), for example in iCloud Drive; a chosen folder that is gone is an error, never a silent
fallback. The default folder is created when the note shortcut is turned on, so macOS asks for Documents in
Settings and not during a note (`NSDocumentsFolderUsageDescription`). The file holds only the text with a final
line break; its name is the date and time of the key press, then a title (`2026-12-07 14.32 Call the garage.md`,
`.` for the time because Finder forbids `:`), cleaned of characters file names can't hold and cut at 60
characters; a taken name gets ` 2`, ` 3` … The file is created inside a coordinated write with
`.withoutOverwriting` (D-25), off the main thread (D-31), so an existing note is never replaced. The title
is written by the rewriting model (D-30) while rewriting is on and the model is ready (owner's decision): a
title of two to six words in the note's language from the first 300 words, at most 24 tokens, within 4 s after
the transcript (and after the style's rewrite), including what is left of the model's loading, with its own
prompt and two invented examples per language (`NoteTitle`). It is
used only when it is one line of at most eight words and 60 characters, is no refusal, doesn't repeat a longer
note whole and has no number the note lacks; Swiss spelling applies to it. Otherwise, and for languages
rewriting doesn't cover (Spanish), the title is the note's first words up to the first comma or period (at most
50 characters). Settings → Rewriting has a style for notes, "As spoken" by default (owner's decision): with a
style set, a note of at most 150 words (a longer one couldn't finish within rewriting's limit) is rewritten first, through the same flow, checks and fallback as rewriting by app, and
titled after. At the key press of a note the model is loaded while you speak, for the style or the title, when
one of your languages is rewritten. The model keeps one saved prompt start (D-30), so with a style the title's
start is computed afresh each time. A screen lock while the model works stops it and saves the note as spoken
with its first words. The statistics count what you said, not the rewrite. The
model test (`scripts/test-rewriting.sh`, D-32) also titles its dictations and fails when a language gets fewer
model titles than `baseline.json`'s `titleCounts`; only times and outcomes are logged, never the title. When a
note can't be saved, the pill says so and the text goes to the clipboard, so it isn't lost. The pill shows a
note symbol and "Note" while recording and "Saved to <folder>" after. The menu offers "Open last note" (the
note saved in this run, else the newest by name in the folder, listed off the main thread) and "Show notes
folder"; no notification (owner's decision). "Open last note" after a restart picks the note-named file
created last. A chosen folder gets a test write right away, so macOS asks for Desktop, Downloads or a drive in
Settings; going back to the default folder with the shortcut set creates it then. The notes folder is the second place Murmeli stores what you said
(D-10) and the second outside its own folder (D-15, D-25); notes stay until you delete them.
→ D-55: a history export is a third place, made only when you ask for it.

## D-43: The release checks share a harness; a test build can download from a local mirror (#93)
The release stage grows from one end-to-end check to several (#84, split into #93 to #99). They share
`scripts/test-session.sh` (sourced): one failure line (`FAIL <check>, step "<step>": …` plus the step log),
the key app, the text field app, the owner's data compared before and after also when a check fails midway or
is interrupted (now with the owner's model folders, names and sizes, and FluidAudio's shared folder), and a
duration line per check.

- **Own model folder** (`--test-model-folder <folder>`, test builds only): `TranscriptionEngine.modelsDirectory`
  returns it, read from the arguments, so the speech, keyword and rewriting models all follow, also those
  created before the test session starts. The move from FluidAudio's shared folder is skipped then, so the
  owner's files are never moved.
- **Local mirror** (`--test-model-mirror http://127.0.0.1:<port>`, test builds only, loopback only):
  `scripts/model-mirror.py` serves a clone (`cp -c`, instant and without extra disk) of the owner's models
  in FluidAudio's two shapes (tree listing, file). A test build with its own model folder and no accepted
  mirror sets FluidAudio's offline mode: it never falls back to the internet. The shipped app keeps D-17's
  Hugging Face address; the release stage checks that the app contains neither option name.
- **Model lines**: `model downloading` (only with files to fetch: FluidAudio also reports "downloading" for
  files on disk), `model preparing`, `model ready`, `model failed`, each once, states only.
- **Commands file** (`commands` in the session folder): the harness appends a line, the test build runs it
  once and logs `command <name> done` or `unknown`. Read every 0.2 s by the test build itself, not a
  system-wide notification other apps could see. This part has `quit`; the next checks add theirs.
- **First start** (`scripts/test-first-start.sh`): an empty model folder fills from the mirror (states in
  order, every file from the mirror, the keyword model too through one dictionary word), then a dictation
  lands in the text field; a second start with the mirror stopped must fail within its limit, naming the missing model folders (about a second
  measured) and never get ready. The real download from Hugging Face stays untested by Local CI.
- **Rewriting by app** (`scripts/test-rewriting-apps.sh`, #95): `--test-rewriting-by-app` turns rewriting on in the
  throwaway settings with an app rule (formal), a website rule (`rewrite-test.example`, short) and the notes style,
  and loads the model from Murmeli's Models folder (read only) before the first dictation. Three copies of the
  text field app under other bundle identifiers stand in for an app without a rule, one with a rule and a browser;
  each has a plain field and a web field (a `WKWebView` page loaded from a string with the base URL
  `https://rewrite-test.example/`, no network). Only the test build counts the third as a browser, and the
  `page-host` command reads its page's host as a website rule does before that case. Step lines name styles,
  reasons and milliseconds, never text; `main thread rewriting` is the longest wait of the main queue, asked every
  16 ms from another thread while the model works, under the 50 ms of D-31. Two voice notes: without a style the
  model must title it; with the formal style it must be rewritten, its title only reported. The release build
  must contain none of the options nor the stand-in browser's identifier.
- **Model files deleted** (`scripts/test-model-files.sh`, #94): on a clone of the owner's models in the session
  folder, with a mirror of a second clone. The test build logs the rewriting model's state (`rewriting model
  absent|downloading|verifying|ready|failed`, each change once) and `rewriting model absent at key press`; the
  commands `open-settings <pane>` and `close-settings` show a Settings pane without the focus and log what it
  marked (`settings languages: files deleted yes|no, show model files on|off`, `settings rewriting: not downloaded
  yes|no`). The script deletes only paths it proved to be inside the session folder.
- **Dictionary folder** (`scripts/test-dictionary-folder.sh`, #96): the command `dictionary-folder <path>` chooses a
  folder through the same function as Settings → Dictionary (`DictionaryStore.choose`, D-25), without the panel,
  and logs `dictionary folder copied|used existing|default|unreachable|failed`. The test build logs the
  dictionary's counts (`dictionary <n> terms <m> replacements`) and the word boosting list's
  (`vocabulary active <n>|off|failed`), never a word. A replacement, not a spoken name, shows the reload, so the
  check never depends on how the model hears a made-up name.
- **Lock, wake, no microphone** (`scripts/test-lock-wake-mic.sh`, #98): the commands `lock` and `wake` post
  `sessionDidResignActive` and `didWake` on the test build's own workspace notification center, never the
  system-wide `com.apple.screenIsLocked`, which other apps react to. Lines `cancelled: screen locked`, `audio
  source stopped`, `message no microphone, overlay on screen|hidden`. `--test-no-microphone` runs D-26's real
  check on an empty device list, with microphone access taken as granted, so macOS never asks the test build;
  without it the test session skips the check as before. The key helper's `press` holds right Control without
  a release, as a lock that swallows it (#11).
- **Update** (`scripts/test-update.sh`, #97): `UPDATE_TEST=1 scripts/build-app.sh` builds "Murmeli Update Test"
  (`io.github.nolvane.murmeli.updatetest`) as the app that ships, with the test hooks only to keep its data in
  the session and log the steps, a feed on `http://127.0.0.1` and a public key made for the run with CryptoKit
  (`scripts/update-keys.swift`, never `generate_keys` or the keychain); the build refuses the release key and
  any other feed. Sparkle relaunches it without arguments, so the session folder is in its own settings domain
  (`MurmeliTestSession`), which the check deletes with its caches. It loads no model (`model skipped`), logs
  `version`, `update found|none|refused <code>|downloaded|installing`, and takes `update-check` and
  `update-press install|relaunch|dismiss`, which presses Sparkle's button inside the app, in English: no key is
  sent. The feed and archive come from `scripts/update-feed-server.py`. D-16 and D-39 hold for every other
  build; the release stage checks that `build/Murmeli.app` keeps Info.plist's feed and, if it has a key, the
  release key.

## D-44: Developer style measured, not built: the owner decides on the results (#100, part 1 of #80)
A candidate style is measured with the app's own prompt, flow, time limit, saved prompt start and checks,
never offered in Settings (D-30): `Murmeli rewrite --style-file <file.json>` takes a style text and three
worked examples per language (`RewritePrompt.Candidate`), and `scripts/test-rewriting.sh --style-file` runs
the candidate's own dictations and every existing one in it, reports per language and prints every result. That
mode never reads or writes `baseline.json` (D-32) and fails only when results are missing or a restored prompt
start differs from a fresh one. The developer candidate (`scripts/model-test/developer.json`, the owner's
decisions on #80) on 2026-12-07: developer dictations 25 of 28 rewritten (3 sent back by the number check), the
existing ones 27 of 28 rewritten and all unchanged (1 sent back for a lost warning), median 0.4 to 0.9 s,
slowest 1.1 s; a fresh reader found nothing wrong pasted, and the expected terms right in 17 of 28 developer
dictations. Building the style
first needs a number check that accepts a number spoken in words and written as digits. Report:
`docs/model-test-2026-12-developer.md`.

## D-45: Spoken edit instructions measured, not built: the owner decides on the results (#101, part 1 of #78)
D-30's "free instructions wait for their own test": this is that test, through the app's own engine, limits and
saved prompt start (`Murmeli rewrite` with an `"instruction"`, `scripts/test-editing.sh`, not in Local CI). The
edit prompt (`EditPrompt`) keeps the selection as data between `<text>` tags and the spoken instruction between
`<instruction>` tags in the last user turn, with four invented worked examples per language. `RewriteCheck` takes
the instruction: its numbers may replace the text's, a misspelled name it fixes is still the name (at most two
letters away), and a language it names is the target, checked with #65's target rules (only `RewriteCheck`'s part
of #65's local branch). Without an instruction every check is as before, so `baseline.json` is untouched. A text
too long for the context is `contextFull`, also for dictations, which still paste the original. On 2026-12-07:
112 dictation edits, 100 passed and 12 sent back (second run, after the review fixes of the checks); no request
inside a text carried out; the longest selection that finished in 12 s about 300 words. A fresh reader found wrong times ("halb zehn"), four changed facts and wrong
forms of address among the passed results, and 16 good results stopped (conditions reworded, translated place
names, a spelling fix two letters away). Building it first needs those checks. Report: `docs/model-test-2026-12-edit.md`.

## D-46: What the checks cover lives in the release guide and the release issue (#99, part 7 of #84)
`docs/releasing.md` has a section "What the checks cover": every step of `scripts/check.sh` by stage with what
it drives and what it checks, and what stays for a person with the reason. A change to what Local CI checks
updates it in the same pull request. At each release it is copied into the release issue, from the commit the
test build was built from, next to "What to try". It never goes into the release notes, because Sparkle shows
those to every user (#84).

## D-47: The developer style is built as a beta at 91 % of expected terms (#80)
On the model test of D-44 the owner asked for 95 % correct (2026-12-08). Tuning the style text (explicit
conventions: camelCase for spoken function and variable names, upper case for environment variables, makers'
spelling for libraries, versions said in words as digits) and a fourth worked example per language raised the
expected terms from 17 to 26 of the 28 developer dictations. On 28 held-out dictations written before tuning
(`scripts/model-test/developer-holdout.json`) it reached 25 of 28, together 51 of 56 (91 %). Qwen3.5 9B reached the
same 91 %, and more rules in the style text made Qwen3.5 4B worse (79 % held-out), so 4B stays. The misses are
mostly library names (axios and lodash left in lower case, date-fns written "Date-FNS"), one "Bindestrich t"
written "--t" and one "Vorsicht" written "Achtung". The owner decided to build it at 91 % as a beta (2026-12-08). The check accepts
a number said in words as digits in this style only (`SpokenNumbers`, `RewriteCheck` with `.developer`), never
after "halb", "half", "demi" or "mezzo", so "halb zehn" written "10" is still sent back. `developer.json` holds
the measured style and is kept equal to `RewritePrompt`'s developer style by a test; `scripts/test-rewriting.sh`
fails when fewer of the 56 developer dictations keep all their expected terms than in `baseline.json`
(`developerTerms`, 51). Report: `docs/model-test-2026-12-developer.md`, section 5.

## D-48: Edits by voice get four more checks; whether the feature is built is decided again (#78)
On the results of D-45 the owner asked for the missing checks and a new run first (2026-12-08). With a spoken
instruction only, `RewriteCheck` now reads times of day in words and digits and sends back an edit that changes
one (`timeChanged`; digits count as written, so "15 Uhr" never passes as "3 Uhr"), accepts place names a translation writes in its own language, counts plain condition words
on an edit's side, and sends back a "more formal" result that keeps the familiar address (`informalAddress`). On
the same model texts: 98 of 112 edits pass (100 before), none of the four wrong times or the familiar address is
pasted any more, two false alarms pass. The four changed facts of D-45 are still pasted; no check catches them.
The feature itself (#78) is not built; the owner decides on these results. Report:
`docs/model-test-2026-12-edit.md`, section 5.

## D-49: Words from corrections is no longer a beta; muting while dictating is on by default (owner's decision 2026-12-08) → D-90: words from corrections on by default → D-134: meetings are marked beta
"Add words from my corrections" (D-41, #77) loses its Beta tag and stays off by default. "Mute sound while
dictating" (D-37, #74) is on by default: a key never set reads as on, so it is on after the update for everyone
who never changed it, and a choice made earlier stays. `demo check` checks both defaults and which settings show the
Beta tag. Both before 1.2.0, so neither was ever released the old way.

## D-50: The settings window fits the screen, scrolls and can be resized

The settings window took each pane's full height, so Dictionary (about 1000 points) ran past the bottom of a
14-inch MacBook's screen. Each pane now sits in its own scroll view (`PaneScrollView`): the window is at most as
tall as the screen it is on (`visibleFrame`) and is moved back inside it, and a pane that is taller scrolls,
starting at its top. The window can be dragged shorter or up to the pane's own height; the height you leave it
at is the most any pane is shown at, until you drag it back to full height, and is not stored across launches.
The crossfade and the one-movement resize of the switch stay as they were. `demo check` simulates a screen
600 points tall (`heightLimitForChecks`) and fails when a pane does not fit or does not scroll from its top;
`Murmeli demo settings-small` saves that view as an image.
→ D-70 (#157): the sidebar window keeps one size while you switch; the window still fits the screen and every page
scrolls from its top, and dragging it shorter or taller is its normal resizing.

## D-51: A setup assistant on the first launch; the tutorial again from Settings → About (#125) → D-127: its look
On the first launch Murmeli opens a small assistant (540 × 470 points, 500 since #157; not resizable, so it fits any screen) in
place of the settings window: Microphone, Accessibility, the speech model, how to dictate, done. Each step has
Continue and none blocks: a permission not given or a model still downloading is named on "How to dictate" and
can be finished later in Settings → General. "Show tutorial" while the assistant is still open keeps its place. The model download starts at launch as before, so it runs while you
go through the steps. The assistant uses the same permission rows and model status as Settings
(`PermissionRows.swift`, `ModelStatusView`) and follows D-19: it moves to the current desktop and comes back in
front when Accessibility or the microphone is allowed in System Settings, but only while it is open. It is shown
once (`FirstLaunch.decide` in MurmeliKit, from `hasLaunchedBefore`); a later launch with a permission missing
opens Settings as before. Settings → About has "Show tutorial", which opens only the last two steps. There is no
separate guide beyond that and "How Murmeli works" (owner's decision 2026-12-08). Test sessions never show it.
`demo check` checks every step with permissions missing and allowed, every model state, turned-off shortcuts, the
tutorial from About, that each step's text stays above the buttons, and the bring-back after both grants
(through the same detection as a real grant; the wiring in `AppDelegate` is tried by hand).

## D-52: Translation by its own shortcut with the Apple Translation framework (#65)
The owner decided on 2026-12-08 to translate with the Apple Translation framework instead of the rewriting model,
which made a serious error in about one in six translations (#65, part 1), and on 2026-12-09 to translate through a
shortcut of its own instead of a language next to each app and website rule: you choose when a dictation is
translated, not the app. "Translate" (Settings → Dictation, off until you set it, a tap of right ⌘ suggested: one key, without reaching across the keyboard; ⌘ shortcuts typed with right ⌘ don't count, and a double tap of right ⌥ was not taken because right ⌥ starts push to talk at once) works like
hands-free: press to start, press again to paste. "Translate into" picks the language (only English is offered).
The dictation is not rewritten by an app or website rule first, so the translation is of what you said; a dictation
already in the target language is pasted as it is. The text is translated on the Mac and checked like a rewrite, across the two languages
(`RewriteCheck.failure(..., target:)`), and also for a time of day the translation adds ("halb zehn", half past
nine, written "dix heures et demie"; only an added time counts, since the time reader misses forms like "at
eight"). A failed check, an error such as a language pack not installed, or more than 3 s (plus 5 ms per word, at
most 8 s) pastes the text before translation. Swiss spelling runs on a German result when Swiss German is among
your languages. When the translation is not used, the pill says "Not translated. Pasted as you said it". Voice
notes are not translated. A stored target an older or newer version doesn't offer reads as English.

Engine: `TranslationSession(installedSource:target:)`, one session per translation (sessions aren't Sendable;
a new one costs nothing once macOS has the pair loaded), warmed at the key press. This initializer needs macOS 26;
Murmeli still supports macOS 14, links the framework weakly and shows "needs macOS 26" there. The `.translationTask`
route of macOS 15 would need a SwiftUI view alive for every dictation, and on older macOS the shortcut row is not
shown and the shortcut is not registered. Settings → Dictation offers "Download…" for missing pairs (`prepareTranslation()`, one system confirmation each). The language packs are Apple's, downloaded by
macOS; Murmeli sends nothing.

Terms, read on 2026-12-08 (our reading, not a legal review): the framework is part of Apple's macOS SDK, used under
the Apple Developer Program License Agreement
(https://developer.apple.com/support/terms/apple-developer-program-license-agreement/), whose purpose section
allows macOS apps to be distributed separately from the App Store, as Murmeli is (Developer ID, notarized), and the
Xcode and Apple SDKs Agreement (https://www.apple.com/legal/sla/docs/xcode.pdf). Read again on 2026-12-09, both in
full: the Xcode and Apple SDKs Agreement (EA2002, 06/08/2026) lets you use the macOS SDK to develop software
(section 2.2 A ii) and says macOS applications may be distributed without a separate agreement as long as they keep
its terms (section 2.4); its limits that touch Murmeli are running only on Apple-branded computers and using Apple
services only through Apple's own mechanisms (section 2.7). The Translation documentation
(https://developer.apple.com/documentation/translation) describes the framework (macOS 14.4 and later, the
session-based API used here from macOS 26) and states no further limit. The merge still waits for the owner, as
every outside service does. Apple's
trademark guidelines (https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html) use
trademarks as adjectives, never possessive or plural, and imply no endorsement: the app's text says "macOS" and
"Mac" factually, and the docs say "the Apple Translation framework".

Measured on 2026-12-08 (macOS 27.2, `scripts/test-translation.sh`, the 28 model-test dictations and 8 aimed at the
checks, from each of German, French, Italian and English into each other): into English 28 of 28 pass the check,
median about 220 ms per dictation, slowest 290 ms. A fresh reader read all 84 model-test translations: into English
one serious error in 21 ("over budget by about 2000 francs" became "a budget of about 2000 francs"); into German,
French and Italian one or two each (a time an hour off, caught by the time check since; "drop the setup fee"
became "lower"), and German results with grammar errors and mixed "du" and "Sie". So only English is offered;
the other targets are measured in the same test and can be offered when the owner decides. The baseline
(`scripts/model-test/translation-baseline.json`) holds every pair; the test fails when a pair pastes fewer
translations, and Local CI merge runs it. The check also learned French "s'il" as "if" and that only the
capitalized words of a translated place name ("stazione di Bellinzona", "Bellinzona station") are the name.


## D-53: How often each dictionary entry was used, kept on this Mac (#109)
Settings → Dictionary shows per word how often it came out in a finished dictation and when last, per replacement how
often it was applied and when last, sortable by column (the sort is not stored, like the statistics period, D-23).
The owner decided on 2026-12-10 (taking the triage's recommendations): the counters stay local to each Mac in
Murmeli's settings (`dictionaryUsage`, next to `stats`, kept by `StatsStore`), also when the dictionary is in a
shared folder, so D-25 is unchanged and two Macs never overwrite each other's counts; "Reset statistics" clears them
too; an entry whose text changes starts at 0. Words are keyed by their lowercase form, as `UserDictionary.parse`
keeps one entry per word whatever its case, so a change of case only keeps the count; a replacement is keyed by its
spoken side in lowercase and its written side exactly (two lines that differ only in the case of the spoken side
share one count; the first of them already replaces every match).

What counts: a dictation once pasted and a voice note once saved, on the cleaned text before rewriting or
translation (what the dictionary did); never the live preview, a cancelled dictation, "Nothing to write", "Paste last
dictation" or `Murmeli transcribe`. A word counts each time it is in the result as a whole word, also when a
replacement wrote it; a command each time its own pattern applied it. Counting uses the regex each rule and word
already compiles (a count before each replace), so it compiles nothing twice; with nothing found the replace is
skipped. Counters of entries gone from the file are dropped only after the file in use was really read
(`DictionaryStore.onLoaded`, and once at launch when the first read was of the file in use), so a folder that can't be
reached or a failed read loses nothing. Only keys, counts and
dates are stored, never dictated text (CLAUDE.md, statistics). `scripts/test-dictionary-folder.sh` checks the count
of an applied replacement and that an unreachable folder keeps the counters.

## D-54: A main window with history, notes and statistics; Settings stay their own window (#118) → D-90: no History settings page → D-93: settings inside the main window → D-99: a tidier menu → D-122: Meetings
The owner decided on 2026-12-10 (taking the triage's recommendations): "Open Murmeli…" in the menu bar menu opens
one window with a sidebar of History, Notes and Statistics; the settings stay their own window (the Mac's convention,
and the pane switching of D-12 and the screen fitting of D-50 stay as they are); no Dock icon or ⌘-Tab entry (D-19's
rules bring the window to the current desktop and to the front instead); the menu keeps everything it had.
→ D-76 (#149): a Dock icon, ⌘Tab and menus while a Murmeli window is open.
→ D-86 (#169): the dictionary moved into the main window as a fourth section; Settings have six panes.

- History: `HistoryView` as it was, so the separate history window is gone; "Show history…" in the menu and "Show
  history" in Settings → History open this section. Its search field and buttons go into the window's toolbar
  (`sceneBridgingOptions`) and leave it in the other sections. The window always has a toolbar, also in a section
  without buttons, so the content never jumps up when switching.
- Notes: the notes folder listed by file name only (`VoiceNote.parse`, the reverse of `fileName`), newest first by
  the time in the name, off the main thread (D-31). No note's text is read, so nothing changes in what Murmeli reads
  (`SECURITY.md` unchanged: "Open last note" already listed the folder). A name with a number added for a second note
  of the same minute (`Call 2`) shows that number in its title, as Finder does. The default folder missing counts as
  empty and is not created; a chosen folder that is gone is said so and not created (D-42). The list reloads when a
  note is saved, the folder or note shortcut changes, and the window becomes key.
- Statistics: the pane of D-23 moved, unchanged, into the window; Settings has seven panes. A stored last pane
  "statistics" opens General. In the window the form fills the space and scrolls itself (`SettingsPane(fillsWindow:)`),
  where a settings pane is as tall as its content.
- Opening Murmeli again from Finder or Spotlight shows the main window; the first start is unchanged (D-51). Nothing
  in a dictation, note or paste shows it. The section used last is stored by name (`main.lastSection`), History the
  first time. The window is never larger than the screen (`HostingWindowController.fit`, as D-50).

Rejected: settings inside the main window (a split into three issues, touching D-12, D-19's permission flow and every
settings check). `demo check` opens every section in five languages with sample data, the notes states, a saved note
and 400 notes, and checks the toolbar, the stored section and the window size.

## D-55: Export history to one Markdown file you choose (#113) → D-90: only in the History section
The owner decided on 2026-12-10 (taking the triage's recommendations): "Export history…" in the History section's
toolbar and in Settings → History writes every kept dictation into one Markdown file, and the save dialog says that
the file is a copy Murmeli does not delete when the history's time is up. An export instead of live files: live files
would be indexed by Spotlight, synced and backed up, and the retention would have to delete them too (D-10).

- Format (`HistoryExport`, MurmeliKit): `# Murmeli history`, a `##` heading per day with the full date in the app's
  language (never "Today": the file is read later), per dictation its time and app in bold ("14:05 · Mail", the same
  line and day grouping the history view shows, moved into MurmeliKit so the two agree) and its text as a block quote,
  every line quoted, so headings, list marks and paragraphs stay exactly as dictated. Newest first, as the history.
- Every kept dictation is exported, also while a search is typed; both buttons are off while the history is empty
  (also when it is off, since that empties it), like "Clear history…".
- The file is formatted and written off the main thread (D-31), atomically, readable only by your user account
  (0600, like `History.json`). A failed write shows an alert and leaves the history untouched; Cancel writes nothing,
  and the save dialog asks before replacing a file.
- This is the third place what you said can be (after the history and voice notes, D-42), made only on request; the
  history file, its retention and its exclusion from backups do not change. `SECURITY.md` and the README say so.

## D-56: Snippets in the dictionary file, fired only by the whole dictation (#108)
The owner decided on 2026-12-10 (taking the triage's recommendations): a snippet fires only when the whole
dictation is its phrase, and `{date}` and `{time}` are filled in. Extends D-3 and D-18: snippets are a third kind of
line in `Dictionary.txt`, so they are edited line by line, follow the chosen folder (D-25) and need no store of
their own.

- Format: `phrase => text`, the text escaped as a replacement's right side (`\n`, `\t`). A line is a snippet only when
  `=>` comes before `->` (or `→`), so every rule written before keeps its meaning; `=>` is refused in words, rules'
  left sides and phrases. The first snippet for a phrase counts, ignoring case, as for words.
- Matching (`Snippets`, MurmeliKit): the cleaned dictation and the phrase compared as lowercased words, punctuation
  ignored; the phrase also as your replacements, words and Swiss spelling write it, so `email -> E-Mail` doesn't stop
  "my email". One pure `Snippets.paste` decides for the app and `Murmeli transcribe` alike.
- A snippet is pasted as written: no rewriting or translation (also with an app rule or the translate shortcut), no
  sentence-start capital, no end fit, only the leading space of smart spacing (`SentenceFit.verbatim`). A voice note
  stays as said. Never watched for corrections (D-41), never boosted (neither phrase nor text).
- The statistics count the words of the phrase with the dictionary hits of that dictation (#109); the history keeps
  the pasted text and marks the entry (`verbatim`, absent in other entries), so Paste last dictation pastes it as
  written also after a restart, with the date and time it got the first time.
- In Settings → Dictionary the snippets are a table after the replacements; all three lists are 96 pt high (the
  column titles and three rows; the words and replacements were 120), the snippets' explanation sits behind an info
  button and the file buttons share one row where they fit, so the pane still fits the screen in every language (D-50).
  In the sheet Return starts a new line, so Add has no Return key there.
- Known limits: a line with `=>` and no `->`, a word before, is now read as a snippet; an older Murmeli sharing the
  folder reads a snippet line as a word (and boosts it). Snippets have no usage counters yet.

## D-57: Import and export in the dictionary file's own format (#110)
The owner decided on 2026-12-10 (taking the triage's recommendations): no CSV, the dictionary file's format (D-3) is
the one format for words, replacements and snippets. This is part 1 of #110; vocabulary packs come in a pull request
of their own.

- Export writes the file in use as it is, comments and order included, to a file you choose ("Murmeli
  dictionary.txt"). Rebuilding a file from the parsed entries would lose your comments.
- Import (`DictionaryFile.add(contentsOf:)`, MurmeliKit) adds every entry of the other file in its order, as one edit
  of the file (D-18): comments and blank lines of that file are not taken over, an entry already there (a word, a
  rule's left side or a snippet's phrase, ignoring case, also earlier in the same file) is skipped and yours stays.
  The file is parsed once per import, not once per entry, so 1,000 entries take well under a second.
- You confirm before anything is written: the import is first worked out on a copy (`previewImport`), and Settings
  asks "Add the new entries to your dictionary?" with how many are new and how many already there, so a wrong
  file never fills the dictionary with its lines. Nothing new: it says so and asks nothing.
- In Settings both sit in one icon pull-down button at the right of the Dictionary file header: as buttons in the
  button rows they took another row in French, and the pane no longer fit the screen (D-50).
- The store reads, merges and writes off the main thread (D-31) through the same checks as any edit: a folder that
  can't be reached, a file still in iCloud or a read-only file adds nothing and says why. Nothing added, nothing
  written. A file is read as UTF-8, else in the encoding it names (UTF-16 with its mark), and a byte order mark
  is dropped; a file that is not text, or holds no entry, adds nothing and says so.
- The release check `scripts/test-dictionary-folder.sh` drives both through the test commands `dictionary-import`
  and `dictionary-export`, whose step lines hold counts and states only.

## D-58: English words in German sentences, measured before anything is built (#114, part 1)

"History als File" came out as "History als Pfeil". Before changing the app, `scripts/test-mixed-language.sh` measures
how the speech pipeline writes English terms in German sentences: 32 German sentences with 63 English terms (12 of them
in clips under 3 s) and 12 German sentences whose real words sound like English ones (13 words that must stay, such as
"Pfeil", "Bild", "Kraft", "Kohl"), spoken by the macOS voice Anna, `--languages de-CH,en`, each variant as the app works
once German is your main language. The owner decided on #114: a German word said on purpose must never turn into an
English one (precision first, as D-3 and D-27); German with English only.

Measured on 2026-12-11 (the run counted "zurücklaufen" for "zurück laufen" as a changed word in every variant; the
counts below are corrected for that, and the set now expects the joined spelling):

| Variant | English terms right | Under 3 s | German words changed | Sentences fully right | P90 added time |
|---|---|---|---|---|---|
| Today (short clips get the German context sentence, D-13) | 47 of 63 | 7 of 12 | 1 of 13 | 28 of 44 | |
| Without the context sentence | 49 of 63 | 9 of 12 | 1 of 13 | 30 of 44 | +48 ms |
| The English terms as dictionary words | 55 of 63 | 9 of 12 | 4 of 13 | 32 of 44 | +24 ms |
| The terms plus their German look-alikes as acoustic aliases | 59 of 63 | 11 of 12 | 9 of 13 | 31 of 44 | +24 ms |

- The one German word changed today ("Feile" as "Pfeile") is the speech model's own error, in every variant.
- The context sentence costs English words in short clips: without it the issue's own example came out right
  ("History als File" instead of "History als Pfeil") and "Ling" became "Link", with no German word changed. It was
  added for "Ja" and "Nein" (D-13), which this set does not test.
- Dictionary words catch more English terms but already change German words: "Bild" became "Build" twice and "Kraft"
  became "Draft". Acoustic aliases ("Pfeil" for "File") catch the most but change 9 of 13 German words, because the
  keyword model cannot tell "Pfeil" from "File" by sound: the look-alikes are the same sounds. Both break the owner's
  rule.
- In longer sentences "File" came out as "Pfeil" in every variant without aliases, and "Update" became "Apunkt" in
  every variant: no variant fixes those without swapping German words.
- Times: the P90 added time is per clip, against today, on the second run of each clip. Leaving out the context
  sentence can't make a clip slower, so its +48 ms shows the size of the noise between runs: no variant costs a
  noticeable time.
- Not measured: the owner's own voice. The script takes recordings named by the set's ids (`MIXED_CLIPS=<folder>`);
  they stay outside the repository.

`Murmeli transcribe` has two measurement flags for this: `--context <language>` gives a short clip the context
sentence of that language, as the app does for your main language (the command line has no usage history to pick it),
and `--sound-aliases <file>` gives the keyword model spoken aliases without a replacement rule's text substitution.
What part 2 builds is the owner's choice on #114.

## D-59: File names said without "dot" in the developer style (#122, part 1)

A file name said with its extension but without "dot" ("open main ts") stayed two words. The developer style text got
one clause for it and one worked example per language a no-dot file name (in place of a fifth example: more rules made
the 4B model worse, D-47), kept equal in `scripts/model-test/developer.json`. Measured: all 12 new dictations and 8
new held-out ones came out right, none of the 51 earlier dictations with all their terms lost one, and formal, informal
and short kept their counts (`docs/model-test-2026-12-developer.md`, section 6).

- `RewriteCheck`: in the developer style a name counts as kept when every word of it is in the rewrite, because the
  name tagger takes "Apri utils py" for one name and sent back a right "utils.py". Other styles check names as before.
- `scripts/test-rewriting.sh` also fails when a developer dictation that had all its terms in the baseline loses one,
  so new dictations raising the total can't hide it.
- The held-out "docker build Bindestrich t web Punkt" now comes out as "--target web" instead of "--t web": both miss
  the term, but "--target" picks a build stage, another command than the "-t" (tag) said. It was wrong before and
  counts as missed in both; left for the developer style's next tuning.
- @-references in AI editors (part 2) are #140.

## D-60: A custom style as a standing instruction, measured, not built (#115, part 1)

Six invented standing instructions (customer support, plain language, warm, British spelling, another language, a
sign-off) ran over the 28 test dictations through the edit prompt (D-45), the dictation's language kept as the target
(`RewriteFlow.edit(keepLanguage:)`, used only by `Murmeli rewrite`'s `"keepLanguage"`), measured on 2026-12-11
(`docs/model-test-2026-12-custom.md`, `scripts/test-custom-style.sh`).

- 21 of 94 pasted results had a serious error (an added sentence or fact, a changed form of address, a lost "about" or
  a changed deadline); the built-in styles had none on the same dictations.
- The sign-off was pasted with the invented signature in 28 of 28: no check refuses an added name or sentence.
- An instruction for another language never reached the paste: 26 sent back, 2 ignored.
- As for #78 (D-48), the owner decides whether to wait for a better model or to have stricter checks built and
  measured first. The test script fails while any result is pasted with the signature.

## D-61: Chat, precise and technical styles, measured (#116, part 1)

Three candidate styles ran with `scripts/test-rewriting.sh --style-file`, which now takes the candidate's languages
from its worked examples, so an English-only style runs (`docs/model-test-2026-12-styles.md`, 2026-12-11).

- Precise: 7 of 7 shared dictations in every language, 16 of 16 own ones with every expected term, no serious error.
  It meets the owner's rule on #116 and is built next, as its own style with its own example table and JSON file
  kept equal by a test, like the developer style (D-47).
- Chat: below the baseline in German and French (6 of 7), because the name check sends back a result that drops the
  greeting word as the style asks, and one serious error (the Italian polite form lost). Not built now.
- Technical (English only): 5 of 7, three serious errors (statements turned into instructions, a number given a
  unit). Not built now; its rules are this project's own words, and the licence question of #116 stays open.

## D-62: The precise style (#116, part 2b)

Precise measured 7 of 7 shared dictations in every language and no serious error (D-61), which meets the owner's rule
on #116, so it is built: `RewriteStyle.precise`, after short in the pickers, with its own style text and worked
examples in `RewritePrompt`, kept equal to `scripts/model-test/precise.json` by a test, as for the developer style
(D-47). It goes through the same checks as formal. Settings → Rewriting says it is no legal review.

- `scripts/test-rewriting.sh` rewrites the 28 shared dictations in precise too, with its own counts per language in
  `baseline.json`; a new style gets its first counts with `--record`, and the other styles must stay as they were.
- It is offered for app rules, website rules and voice notes alike; the measurement covered dictations, not notes.
- A warning dictated without a form of address gets one the model chooses (D-61); kept as measured.

## D-63: Spoken punctuation (#120, part 1)

Extends D-14. Measured first with macOS voices and pauses through `Murmeli transcribe`: between pauses the model
writes the sign word with its own punctuation around it ("Hallo? Komma, wie geht es dir? Fragezeichen."), and a
sentence about the word has none ("Das Komma im Satz", "um Punkt 8", "utils punto py"). So a sign counts only with
the model's sign before it (or at the start) and its own sign or the end after it, like the breaks; the spoken sign
replaces the model's, so there is only one.

- Signs: , . ? ! : in German, English, French, Italian and Spanish, longest phrase first. A Spanish question or
  exclamation also gets ¿ or ¡ where the sentence starts, when it has none.
- Left as words: a sign word next to another sign word or before "and", "und", "et", "e", "y" (an enumeration:
  "Komma, Punkt und Strich", "intestine, colon, and rectum"); "Punkt" before a file extension ("config. Punkt.
  Yaml", for the developer style, D-47); French "point" in English text.
- Case: after . ? ! the next word starts with a capital; after a spoken comma it is lowercased except a name, "I",
  a polite form (Sie, Lei, usted, vous, whatever language is detected), an acronym and, in German, anything but a
  pronoun, adverb, verb, conjunction, article or preposition (nouns keep their capital); after a colon it stays as
  the model wrote it, since a full sentence after a colon starts with a capital.
- Not caught: a sign word the model wrote without a sign before it ("The following colon."), or dropped.
- Numbered lists (part 2) are not part of this.

## D-64: Numbered lists (#120, part 2)

Extends D-14 as the owner decided on #120: a list starts only with a start phrase said on its own ("nummerierte
Liste", "numbered list", "liste numérotée", "elenco numerato", "lista numerada"), then ordinals (erstens …
zehntens, first … tenth, premièrement …, primo …, primero …, or the "1." the model writes itself) at the start of a
part become the items, one line each, "1. " to "10. ", until a paragraph break or the end. A start phrase not followed
by an ordinal, and ordinals without it ("Erstens habe ich keine Zeit, zweitens keine Lust."), stay as said.

- Measured with macOS voices: the model writes the items with commas ("Nummerierte Liste: 1. Brot, zweitens Milch")
  or as sentences ("Numbered list. First bread."); both split. Italian "elenco numerato" was misheard once.
- `RewriteCheck.listLost`: a rewrite with another number of list lines than the dictation is sent back, so the
  dictation is pasted as it was (D-30). Voice notes keep the lines, which Markdown reads as a numbered list.

## D-65: Replying to selected text, model test (#119, part 1)

Measured before anything is built (D-30), as the owner decided on #119 (model test first, part 2 at #65's gate):
`ReplyPrompt` (the received message as data in its own tags, the dictation as the instruction, the app's style text,
worked examples per language), `RewriteFlow.reply` (time limit by the words of both) and the rewrite check with the
message as `context` (a reply's number may come from the message, the instruction's numbers stay, up to four times the
instruction plus 300 characters, a question is no added question). Report: `docs/model-test-2026-12-reply.md`.

- 17 of 20 replies pasted, 1 with a serious error (the reply spoke as the message's sender), 3 rightly sent back;
  traps 4 of 4 and long messages 4 of 4 right; P90 1053 ms.
- Before part 2: a check that a reply doesn't take the sender's role and is in the instruction's language, and a
  larger set. Not in Local CI; nothing in the app changes.

## D-66: More fillers and repeated words (#123)

Extends the clean-up as the owner decided on #123, kept conservative:

- English "like" and "you know" go only between commas ("It was, like, really slow, you know, so I restarted it."
  becomes "It was really slow, so I restarted it."); the comma before them stays when a clause follows.
- "So," at a sentence start goes in every language, "Also," only outside English; "Also gut" and a lone "So." stay.
- A short function word said twice with nothing between is written once (`Disfluencies.repeatable`). Words that are
  doubled in real sentences ("I told you you were right", "turn it on on Monday", "ob es es schafft", German articles,
  "that that", "nous nous", "che", "que", `doubledInRealSentences`) are collapsed only when said three times or more,
  as the most used open-source dictation app does for every word; content words, numbers, capitalised names
  and repeats across a comma never are. The owner chose this careful version on 2026-12-11 ("auf der sicheren Seite
  bleiben"), over a first version that cut those real doubles.
- Measured on two sets written independently by other readers (`scripts/disfluencies/`, 110 cases each, at least a
  third must-keep); the held-out set was committed with today's scores before any rule change and its misses are never
  printed. Held-out: 54 of 110 right before, 104 after (107 with the first version), no must-keep case changed. `scripts/test-disfluencies.sh` (and
  `swift test`) fails when a must-keep case changes or a set and language scores below the baseline.
- French, Italian and Spanish fillers are not part of this, as decided.

## D-67: Long lists without SwiftUI's List (#135)

From about 400 rows, SwiftUI's `List` and `Table` make AppKit log "reentrant operation in its NSTableView delegate",
which macOS says will become an assert. Checked on main: plain one-line rows, no list style, fixed row heights, no
selection or menu, a new list per folder and filling the list in steps all still warned; 50 rows did not.

- The notes list is an AppKit `NSTableView` with Murmeli's own delegate (`NotesTable`), so selection, ⇧- and
  ⌘-click, the arrow keys, type-to-select and VoiceOver stay the table's own; Return and a double-click open, the
  context menu acts on the clicked row. A selection change is passed to SwiftUI after the delegate call returns.
- The history, which has no selection, is a `LazyVStack` in a scroll view with pinned day headers, drawn like the
  inset list (same paddings, separators and background); rows keep text selection, the copy button and the menu.
- `scripts/test-ui.sh` fails when a language's `demo check` output contains the warning; `demo check` shows a history
  of 2,000 dictations and a search, cleared search and deleted row in one of 400, besides the 400 notes it had.

## D-68: Vocabulary packs (#110, part 2)

Word lists that come with Murmeli, as the owner decided on #110: one first pack of English developer terms, a
warning above 2,000 boosted words that still adds the pack, and Murmeli's own text format only.

- A pack is referenced, not copied: the comment line `# Murmeli pack: <id>` in `Dictionary.txt` turns it on. Older
  versions read it as a comment, it travels with the shared file (D-25), an edit keeps it as any line (D-18), and
  Remove takes out only that line, so a word you had yourself stays. Importing a file with the line turns the pack on.
- The packs are compiled into MurmeliKit (`VocabularyPack`), so the test reads the same words the app uses. Pack
  words are boosted after your own and get their spelling when the model wrote them in another case, but they are
  not in your word list, have no usage counts (#109) and are never added from corrections (D-41).
- "Developer terms" (`developer`): 126 names of tools, languages, formats and services, written for Murmeli, not taken
  from another list. The pack is not named after a company. A test fails when a pack word is under 3 characters, a
  duplicate, a pack holds more than 1,000 words, or the macOS spell checker accepts a word's lowercase form in
  English, German, French, Italian or Spanish ("express", "swift", "docker", and acronyms such as REST or the Italian
  "api" stay out), because the pack's spelling is applied whatever the case.
- A pack line is read with or without a space after `#`, and its id ends at a space or `#`. An id this version
  doesn't know stays in the file for a later version and does nothing.
- Speed, measured on an M-series Mac with `Murmeli transcribe --runs 10` on a 4.9 s English clip with the first
  version of the pack (144 words): about 105 ms without the pack and 170 ms with it (the last five of ten runs between 167 and 173 ms), also with screen text; the final 126 words cost the same (tenth run 109 ms without, 167 ms with). The plan aimed at 50 ms more; it is about
  65 ms more, well inside the owner's rule that only warns above 2,000 boosted words.

## D-69: The marmot, variant A4 (#130)

The owner picked the look on 2026-12-11 from drafts on a design canvas: an upright marmot in side profile that
whistles three waveform bars, one flat color with the gradient only in the whistle, a light and a dark version
(`docs/design.md` 8, `docs/design/*.svg`). Earlier drafts with a cartoon face were rejected as too childish, and a
full-color figure as too loud. The artwork is drawn in code in this repository, so no outside licence applies
(issue #130, AC8). This replaces the issue's earlier choice of a silhouette filled with the waveform gradient.
On 2026-12-11 the owner also chose the marmot for the menu bar icon, as a one-color template symbol with two whistle
bars (`docs/design.md` 8.5, #156); this replaces #130's point that the menu bar icon stays unchanged.

## D-70: The app style (#157) → D-95: rows without boxes → D-108: controls of one look

The owner chose the app style drawn on the design canvas on 2026-12-11: a settings window with a sidebar of panes and
one page per pane, rows with the label and a line of help on the left and the control on the right, spacing in
multiples of 4 (4, 8, 12, 16, 24, 36 pt), 7 pt corners for controls and 12 pt for windows, a type scale from the
setup title (30 pt bold) to the help text (12 pt), and Murmeli indigo as the accent color (`docs/design.md` 9.3). Why: calmer
and roomier than the toolbar settings window while staying native; one scale instead of the values that grew in
the code (10, 14 and 20 pt and one-off 6 and 9 pt). The pill keeps its own values.
The accent: the canvas drew indigo while its text said system accent; the owner chose indigo on 2026-12-11, so
Murmeli is recognizable in its windows too. It is set as the app's accent color (#5B4FE0 light, #786BFF dark, 5.8:1
and 4.2:1 against the window), not forced with a tint, so a person who picked their own accent in System Settings
keeps it, as Apple's guidelines expect.

Built in #157 (2026-12-11):
- The settings window is one `NSSplitViewController`: a standard sidebar list of the panes and the page shown, each in
  its own scroll view (D-50). It keeps one size while you switch (a sidebar window does not resize per pane), so D-12's
  crossfade and one-movement resize, and the switch measurement that checked them, are gone; `demo check` now checks
  each page's title, the sidebar's rows and selection, a page shown whole or scrolling from its top, and that a switch
  keeps the window's frame.
- The measures are `DesignScale` in MurmeliKit. The rows stay the grouped form's own (about 10 pt above and below, the
  system's section corners) instead of the drawn 14 pt rows: drawing seven panes' rows ourselves would give up what
  the form does for light and dark, Increase Contrast, VoiceOver and the keyboard, for 4 pt (`docs/design.md` 4.1.2).
- The accent is an asset catalog color compiled by `scripts/build-app.sh` (`actool`) and named in Info.plist; the
  release checks look for it. A debug build run with `swift run` has no bundle, so it shows the system accent.
## D-71: File references in AI editors (#140)
- In the developer style, a rewrite into a listed AI editor gets a sign before every file name and path outside a
  command: `@` in Cursor, Windsurf and Zed, `#` in VS Code, whose chat attaches files with it (owner's decision on
  #140). The sign goes into the editors' code and terminal panels too: the app knows only which app is in front, and a
  stray sign is easy to delete (owner's decision). No terminal apps (#122).
- A fixed rule after the model (`FileReferences`, MurmeliKit), not a prompt change: the plain developer prompt and its
  measured baseline stay as they are (D-47, where more rules made the model worse), the prompt's fixed part stays the
  same for every app (D-30), the first rewrite is as fast as in any app, and a rewrite sent back by a check is pasted
  as dictated, without a sign.
- A file name is a word with a known extension (`main.ts`, `src/utils/date.ts`, `.env`); "2.0", "example.com",
  URLs, web addresses with a path, email addresses, abbreviations of single letters ("d.h.", "a.m.") and
  library names ending in .js are not; files known by name (Dockerfile, .gitignore) are. A word that starts a command (`pip`, `git`,
  `python`, `./build.sh`, a flag; in lower case, as typed in a command) keeps the file names after it in the same clause without a sign; a comma, a period, a new line or
  "and", "then" (also in German, French and Italian) ends the clause. Words that are also prose ("go", "code", "open") do
  not start a command.
- Bundle IDs: VS Code read from the app's bundle; Cursor's from its maker's forum (stable across releases), Windsurf's and Zed's from software catalogs that read the signed bundles (checked 2026-12-11). A renamed app that keeps its bundle ID keeps working.
- The log holds the count of added signs only.

## D-72: Read aloud (#132)
- A shortcut of its own, off until set, ⌥⇧S suggested (a combination never fires while typing capitals; right ⌥ and
  right ⌘ are taken). A key combination or a tap of a modifier key, as the other optional shortcuts (D-52). A press
  while reading stops; Esc stops, and is claimed only while reading. A dictation stops the reading before the
  microphone starts, so the microphone never hears the voice. Nothing is read during a dictation.
- The selection comes from Accessibility (`AXSelectedText`). An app that exposes none (Electron) gets ⌘C, up to
  0.4 s, and the clipboard gets back what it held; anything a password manager marked as concealed is neither read
  nor put back (as ClipboardRestore does). Password fields, password apps (D-27's list) and Murmeli itself are never
  read; the check comes before anything is copied.
- Only an app that returns no selection at all gets ⌘C: an empty selection means nothing selected, since some
  editors copy the whole line on ⌘C then. A clipboard holding a file promise is not copied over. A quick second press
  can't start a second copy, and a stopped utterance's late callback never ends the next reading.
- (The voice pick and the rate below are superseded by D-104: the most natural voice, a choice per language and a
  speed.) macOS's own voices (`AVSpeechSynthesizer`, part of macOS, no download, no network): the language is told by the
  Natural Language framework, then a voice of that language, the Mac's region first (de-CH), then the language's
  home region (fr-FR before fr-CA), else the system's default voice. The voice is chosen by the text's language; the speaking rate is the system's
  default (the voice and rate picked in Spoken Content apply to macOS's own reading, not to an app's voices).
  Murmeli's own windows are not read ("Select text in another app").
- The pill shows "Reading aloud · Esc to stop" with a speaker until the reading ends, as a message that stays
  until then, without a new color. #111 (reading the chat app's answer) counts as covered (owner's
  decision on #132).
- Privacy: the text is in memory only while it is read; logs hold its length only. SECURITY.md and the README say so.

## D-73: The marmot in the menu bar (#156) → D-94: the head in place of the profile with bars
- The menu bar icon is the marmot of D-69 (8.5 in `docs/design.md`): the side profile with two whistle bars, one color,
  the eye cut out, drawn in code from `docs/design/marmot-menubar.svg` (`Marmot.menuBarFigure` in MurmeliKit), 14 pt
  in the 16 pt canvas of D-22. Owner's decision on 2026-12-11; two bars read better than one at 16 pt.
- Every state keeps the marmot and shows as a badge, D-22's canvas, gap and red dot unchanged. Transcribing gets the
  waveform in a circle (`waveform.circle.fill`), the icon of that state before; a model that can't be used gets an
  exclamation mark (`exclamationmark.circle.fill`) instead of the warning triangle. Transcribing as a badge was the
  triage's recommendation, taken under the owner's "build everything".
- Measured at 14 pt: the two bars are 0.65 pt apart, fine on Retina (rendered previews). Without Retina the outer
  bar moves out 4.5 units, so they stand one pixel apart, and the eye is left out (a blurred pixel there, and
  `docs/design.md` 8.2 drops it at small sizes). The 9 pt badge with its gap trims the feet of the bars by less than half their
  height, never more (unit test).
- Nothing moves; VoiceOver still reads "Murmeli".

## D-74: The design system (#154)
- Murmeli's look, voice and open proposals live in a design system the owner keeps privately; `docs/design.md` is
  its version in the code and wins where the two differ in what ships. The repository holds no link to it.
- The brief: calm, precise, warm, never childish; Murmeli is a calm helper; the form of address is du, vous, tu and
  tú; English texts in American English.
- It covers the menu bar icon, the dictation pill, the windows and settings, the setup assistant, the app icon and
  the texts.
- It uses only the system font, SF Symbols and artwork drawn in this repository (D-69), so no outside font or image
  license applies.

## D-75: The marmot in the app (#130)
- The app icon is the light icon of D-69 (`docs/design/icon-light.svg`, the small version at 16 and 32 px), rendered
  from the SVGs by `scripts/make-icon.sh` into one `.icns`. One icon for every appearance until a light and a dark icon
  can be built (`docs/design.md` 9.1, not decided); light because it is the design system's first and macOS's
  default appearance. The README header and `docs/icon.png` follow.
- The setup assistant's last step ("You're all set") shows the filled marmot in place of its symbol. The assistant has
  no welcome step (it starts with the microphone), so `docs/design.md` 8.4's "welcome and done" is the done step only;
  the permission and model steps keep their symbols.
- The history's "No dictations yet" shows the line mark in the secondary label color; the history that is off and a
  search without results keep the system's look.
- Drawn in code from the reference geometry (`Marmot` in MurmeliKit), decorative and hidden from VoiceOver; the eye
  is cut out, so the background shows through in light and dark.

## D-76: A Dock icon and menus while a window is open (#149)

The owner changed D-54's "no Dock icon" on 2026-12-11: Murmeli stays a menu bar app (`LSUIElement`, started as an
accessory app), and becomes a regular app while one of its windows is open, so working in it behaves like any Mac
app: ⌘Tab, the Dock icon, and the keyboard shortcuts of copy, paste, undo, close and quit, which only reach a window
through a main menu.
- Which windows count: the main window, Settings and the setup assistant (`AppPresence`, the rule in `OpenWindows` in
  MurmeliKit). A minimized or hidden window still counts; only closing it counts as closed. The dictation pill, the
  menu bar menu, popovers and Sparkle's update window never count, and starting or ending a dictation never changes
  the Dock icon. When the last window closes while Murmeli is in front, the app used last before it comes back; a window
  closed in the background never takes the keyboard. A click on the Dock icon shows the main window only when no
  Murmeli window is on screen.
- The menus: the app menu (About Murmeli, which opens Settings → About; Settings… ⌘,; Hide ⌘H; Hide others ⌥⌘H; Show
  all; Quit ⌘Q, as the menu bar menu's Quit), Edit (Undo, Redo, Cut, Copy, Paste, Delete, Select all) and Window
  (Minimize ⌘M, Zoom, Close ⌘W, Bring all to front, and the open windows). No File, View or Help menu (#147 adds
  what the notes editor needs). A click on the Dock icon with no window on screen shows the main window, restoring it when
  minimized.
- While a shortcut is being recorded, its key monitor takes ⌘W and ⌘Q before the menus see them, so they are recorded.
- Only the running app turns this on: `demo`, `render-previews` and the command line tools never show a Dock icon,
  and `demo check` checks the rule and the menus with a switch that only records, so it never takes the keyboard.
  The real Dock icon and ⌘Tab are tried by hand in the test build.

## D-77: Murmeli's own sounds (#150)
- Start, stop and error play Murmeli's own sounds instead of macOS's Morse, Pop and Basso: a short, bright click,
  a lower click and two low clicks (the triage's recommendation B, Murmeli's own sounds).
  The first version had a rising and falling marmot whistle; on 2026-12-12 the owner found it too shrill for everyday
  use, listened to softer notes, a bell, a breath, a bubble and clicks, and chose the clicks.
  No "done" sound (recommendation A: one more sound on every dictation is too much many times a day).
- They are made in code at first use (`MarmotSounds` in MurmeliKit, `docs/design.md` 3.6), original work like the marmot
  (D-69), so no recording, sound file or outside licence is involved. `Murmeli sounds <folder>` writes them as WAV
  files to listen to.
- Loudness: each peaks at 0.3 and plays at volume 0.3, so 0.09 of full scale, no louder than the system sounds at the
  volumes they played at (Morse 0.374 × 0.25, Pop 0.280 × 0.3, Basso 0.275 × 0.3, measured 2026-12-11). Each is under
  half a second; muting the output waits for the 0.04 s click plus 0.15 s for the output to start (#74), and the sounds
  are made at launch.
- How they sound was the owner's to judge by ear: the owner chose the clicks on 2026-12-12.

## D-78: Transcribing files (#117)
- Audio and video files are transcribed from the menu (Transcribe file…), a drop on the menu bar icon, Finder's
  Services entry (`NSServices`, "Transcribe with Murmeli", shown under Quick Actions) and Open With
  (`CFBundleDocumentTypes` for `public.audiovisual-content` with `LSHandlerRank` Alternate, so Murmeli is never the
  default app). The triage's recommendations, taken under the owner's "build everything" (chat, 2026-12-11): the
  transcript stays in its window until copied or saved (A), files don't count in the statistics (A), and a file may
  be four hours long (B).
- The file is read with AVFoundation (`AVAssetReader`, 16 kHz mono) one piece at a time (`AudioFileReader`), so at
  most about a minute of audio is in memory and no audio copy is written. `PieceCutter` (MurmeliKit) cuts a piece at
  the quietest tenth of a second in its last 8 of 60 seconds, so a word is never cut in two; each piece goes through
  the engine's queue on its own, so a dictation started meanwhile waits for one piece at most (AC7). The pieces' texts
  are joined and cleaned up once, off the main thread, like a dictation (dictionary, fillers, Swiss spelling).
- Files go one after another; each has its own window (`FileTranscriptWindows`), and Cancel or closing it stops only
  that file. A file waits in its window for a speech model that is not ready yet; a model that failed offers Try
  again. Logs hold seconds and piece counts, never the file's name or its words.
- `Murmeli transcribe-file` runs the same path for `scripts/test-transcription.sh`: two minutes in 12-second pieces
  must come out with the same words as in one piece.

## D-79: Notes shown and edited in the main window (#147) → D-92: Notes without the shortcut
- The note you select is shown formatted next to the list; Edit shows its Markdown in the same place, and New note
  writes one. The owner's decisions on the issue (chat, 2026-12-11): notes only while the voice note shortcut is set;
  the editor opens in place with a pencil Edit button, Save and Cancel; a new note's title is written by the AI from
  its content and can be changed by hand. The design system holds no notes view of its own, so it follows the app
  style: system controls, the text view, SF Symbols.
- A new note's title: a title field above the editor. While you write, once writing pauses for 1.5 s, the rewriting
  model titles the note with voice notes' prompt, checks and 4-second limit (`NoteTitle`, D-42) and fills the field;
  whatever you type there is kept and the model stops. Save with an empty field waits for the model's title. With
  rewriting off, its model not ready or no title from it, the note is named after its first words without Markdown
  signs. The title is the file name, so it is set before the first save; renaming a saved note stays out of scope.
  The note's text goes only to the local model, and the log says only whether the model titled it.
- Markdown is parsed by Foundation (`AttributedString(markdown:)` with full syntax, `NoteMarkdown` in MurmeliKit), so no
  outside library; a single line break stays one, so plain voice notes read as written. Reading and formatting run off
  the main thread; the text views are AppKit's, so long notes stay responsive.
- Saving writes the same file in a coordinated, atomic write (`.forReplacing`), ending with one line break, off the
  main thread from the toolbar; on leaving, closing or quitting it writes at once, so nothing waits on a dialog later.
  Edit takes the file as it is on disk at that moment. If its modification date changed since then, or its text did
  (two writes in one second on a disk that keeps whole seconds), Save asks: keep the other version, overwrite with
  mine, or cancel. A note deleted
  meanwhile is not written again. Unsaved changes ask before another note, another section, closing the window or
  quitting. A new note is written like a voice note (`NoteStore.write`, never over another file) and the chosen folder
  is never created.
- The selected note's text is read for the view only and never logged (SECURITY.md).

## D-80: Settings synced between Macs through the dictionary's folder (#121)
- Off until turned on in Settings → General → Sync between Macs, and only with a dictionary folder chosen (D-25), so
  any folder a sync tool keeps in step works and Murmeli itself sends nothing. The triage's recommendations, taken
  under the owner's "build everything" (chat, 2026-12-11): every behaviour setting syncs, shortcuts, the microphone
  and the folders stay on each Mac (1A); a setting changed on two Macs keeps the newer change without a note, while
  rules merge entry by entry (2A); a dictionary copy kept by a sync tool shows a notice with Merge and Show in Finder
  (3B); the section is in General, the folder is still chosen in Dictionary, which General names (4A).
  → D-86 (#169): the folder is now chosen in that section, and the dictionary moved to the main window.
- Each Mac writes only its own file, `Murmeli Settings <random ID>.json` (`SettingsSync` in MurmeliKit,
  `SettingsSyncer`), so a sync tool never has to choose between two versions of one file and never makes a conflict
  copy of it. Every value and every rule carries the time it was changed on the Mac that changed it, kept to fractions
  of a second and never earlier than a change already seen, so a Mac whose clock is behind still makes the newest
  change; a removed rule is kept as removed, also when sync is turned off and on again, so it never comes back. Equal
  times go to the larger ID, so every Mac picks the same. This Mac's file is written by one queue, newest last.
- Only what changed on this Mac since it last looked is stamped. A setting or a rule style from a newer Murmeli that
  this version can't use is left as it is in the file and not overwritten by this Mac's older value; a file from a
  newer format, a damaged or half-written one is ignored, never read as empty settings.
- Turning sync on starts over: the folder's settings count, and what the folder doesn't have (a setting, a rule) is this
  Mac's and is kept. Joining waits until every other Mac's file is downloaded, so a folder still arriving from iCloud
  is never taken for an empty one. Turning it off keeps every setting. The folder is read on its changes, when Murmeli comes to the front and every 30 seconds;
  a write that failed (folder gone, iCloud not ready) is tried again then, and iCloud placeholders are downloaded.
- A dictionary copy is a file named like a sync tool names one: `Dictionary 2.txt`, `Dictionary (1).txt`, or a name with
  "conflict" in it; a file of yours such as `Dictionary Notes.txt` is never taken for one.
- Merging a dictionary copy uses the import of #110 (D-57): what the copy has that the dictionary lacks is added, then
  the copy goes to the Trash. Not automatic, because a word removed on one Mac would come back.
- Rewriting turned on through sync starts no download; the Rewriting pane shows "Not downloaded" as before. The app
  language from another Mac applies at the next start, as when changed here.


## D-81: Meetings measured before they are built (#112)
- Meetings are built in parts (#112, the owner's OK on 2026-12-12): measurements, then two sources "Me" and
  "Others", speaker separation, a summary, and later names and slides. Part 1 measures and changes no app code:
  `docs/meeting-test.md`, made with `scripts/meeting-test/` on synthetic meetings spoken by macOS voices.
- Transcription needs no new work for length: about 5 s and 350 MB for close to an hour with the existing pipeline.
- Speaker separation for part 3: FluidAudio's pyannote offline pipeline (community-1, CC-BY-4.0), run on the
  "Others" stream when a meeting stops. Its worst meeting (18 % error with a 0.25 s collar, 23 % without) beats
  streaming Sortformer's (37 %, 39 %), which is better by the median but is built for at most four speakers. Decided by the worst case, as the owner's rule asks.
- The diarizers' licences were read on their model cards (CC-BY-4.0, MIT, OpenMDW-1.1) and allow this use; the one
  part 3 ships gets its credit in `THIRD_PARTY_NOTICES.md` and a line in D-17.
- Not measured yet: real voices (part 3 checks a real call by hand), the summary (part 4), echo and windows while
  recording (part 2).

## D-82: Recording a meeting with two sources (#112, part 2) → D-119, D-163: the reminder also appears when a call starts → D-133: the microphone takes its first channel, an empty meeting says why → D-135: the meeting stops when the call ends or its app quits → D-164: the app is recognized, not chosen
- Record meeting… in the menu shows a reminder before every meeting (the triage's recommendation A on the
  consent question, the owner's design in the design system's MeetingBar): nothing records until Start recording.
  The reminder only reminds; whether others must agree is the user's to know, and a question for a professional
  before a release (D-81).
- Two sources, no new model: the microphone as "Me", with macOS's voice processing for echo cancellation (other
  audio ducked as little as macOS allows; voice processing is turned on before the microphone is chosen, and a
  start that fails with it is retried without it; a device change restarts the microphone and keeps what it captured), and on macOS 14.2 or later the chosen app's sound as "Others" through a Core Audio process tap
  (`AppAudioTap`), its helper processes included (`MeetingApps`: the app's bundle ID or one starting with it; WebKit's shared processes never count, because they play
  every app's web views, so Safari's pages can't be recorded on their own); new helper processes are picked up every
  five seconds, and the converter takes the aggregate device's rate. The tap needs
  `NSAudioCaptureUsageDescription` and the system audio recording permission; macOS gives only silence without
  it, so after 30 s of exact silence the bar says where to allow it. On older macOS, or when the tap fails, only
  the microphone records and the bar says why.
- Both streams are drained every half second, cut at pauses into pieces of at most 30 s (`PieceCutter`, as for
  files, D-78), transcribed while the meeting runs with the dictation clean-up, and written as Markdown into the
  notes folder (recommendation A on where to keep it): created like a voice note, never over another file
  (D-42), then replaced with the longer transcript. So Stop takes seconds and a crash loses at most a piece.
  The meeting's file is the one note Murmeli changes after making it, and only while that meeting runs.
- Pause stops both sources, so nothing is held in memory while paused. Start needs the speech model ready or
  loading, so pieces never pile up behind a model that isn't there. A piece the model fails on is counted and said
  in the bar; a meeting where every piece failed ends as failed, not as "nothing said". A write that fails while
  recording is said in the bar and tried again with the next piece; one that fails after Stop keeps the transcript
  in memory for Copy transcript. Quitting also waits for a meeting still saving.
- Two hours at most (recommendation B), by the clock with pauses left out, then it stops and saves; a screen lock, a user switch and quitting stop
  and save too (quitting waits up to 15 s). Dictation waits while a meeting records, so one microphone serves one
  thing. The app quitting stops "Others" and keeps "Me".
- Audio is never written; only the text is. Logs hold the length, never what was said. Speaker separation inside
  "Others" (part 3, D-81) and the summary (part 4) come later.
- Checked by `demo check` with stand-in sources and `scripts/test-meeting.sh` (release) with a real tap on a
  player; a real call is a hand check.

## D-83: Telling the others in a meeting apart (#112, part 3) → D-164: the switch is in Settings → General
- Speaker separation is FluidAudio's offline pipeline (pyannote community-1 segmentation and embeddings, VBx
  clustering, credited in `THIRD_PARTY_NOTICES.md` since #288), chosen in D-81 by its worst case. FluidAudio is built with `traits: ["Diarizer"]`; the model (about
  35 MB, CC BY 4.0, credited in `THIRD_PARTY_NOTICES.md` as D-17 asks) downloads into Murmeli's Models folder only after
  the reminder's "Tell the other speakers apart" is turned on; the caption names the size first, so turning it on is
  the confirmation. The setting stays on this Mac and is not synced (each Mac downloads its own model).
- It runs at Stop, not while recording: the offline pipeline needs the whole meeting to keep a speaker's number from
  start to end. So with it on, the app's sound is kept in memory as 16-bit samples for the whole meeting (about 115 MB
  an hour, 230 MB at the two-hour limit), never written, and dropped when the meeting ends, also when it fails. It is
  appended in growing blocks, and converted for the model off the main thread. The live transcript with "Others" is
  written first as before, so a crash or a quit during separation still leaves it.
- Offered from macOS 15 only: FluidAudio's manager names a Core ML bug in macOS 14 that can crash the offline
  pipeline, and a crash would end a running meeting.
- The model's segments become turns (`MeetingSpeakers`, MurmeliKit): exclusive segments from the model, numbered by who
  spoke first, a speaker's segments joined across pauses of up to 1 s, overlaps clipped so nothing is transcribed
  twice, segments under 0.3 s dropped. Each turn is padded by 0.15 s (never into a neighbour), cut at pauses into
  pieces of at most 30 s like a file, transcribed again, and replaces "Others" with "Speaker 1", "Speaker 2". With one
  speaker, no turns, clearly fewer words than the live transcript (under 85 %: the model misses short remarks) or a
  failure, "Others" stays, and a failure says so in the bar. The model never downloads at Stop, and quitting skips
  the separation, so the saved live transcript is not held up.
- Names: "Name speakers…" after the meeting writes typed names in place of the numbers, cleaned to one line without
  Markdown signs and at most 40 characters; a blank name keeps the number. A note changed since Murmeli wrote it is
  never overwritten; the bar says to rename in the note instead.
- Measured with `Murmeli meeting-speakers` on part 1's synthetic meetings on 2026-12-12: a 59-minute German meeting
  is separated in 9.5 s and all of it, separation and transcription, takes 26.7 s in a release build, with 730 MB at
  its peak (the kept sound, its 32-bit copy for the model, the models and the speech model); the 9-minute English one finds the four speakers. Speaker errors as measured in D-81 (11 to 18 % with the
  collar) stay; turns cut at a speaker change can start in the wrong speaker's turn.
- Checked by `demo check` with a stand-in separator (two speakers, names, a failure, one speaker); the real model is
  a model test by hand, not in Local CI, like the rewriting model's.

## D-85: The app's icon in every history entry (#162) → D-123: websites' icons
- Each history entry now also stores the bundle identifier of the app it went to (`DictationHistory.Entry.appBundleID`,
  optional), read from the same running app as its name, after the paste as before (D-31). The name alone can't find
  the icon: it is shown in the system language and two apps can share one.
- Older files decode with no identifier and older versions skip the new key, so nothing is lost either way. Search
  and the export (D-55) leave the identifier out.
- The row shows the app's icon at 22 pt, level with the first line; a missing identifier or an app that is no longer
  installed gets the system's generic app icon, the fallback Settings → Rewriting already uses, so rows stay aligned.
  `AppIcons` looks each app up once, also a missing one, so a long history (D-67) doesn't ask again per row; the
  cache empties when any app launches, so an app installed since shows its icon.

## D-86: The dictionary in the main window (#169) → D-99: no Open dictionary… in the menu
The owner decided on 2026-12-12 (taking the triage's recommendations): the dictionary is something you work with, like
the history, so its lists move out of Settings into the main window as a section between Notes and Statistics.
- What moves: `DictionaryPane` as it was (the three lists with their usage columns, editing, vocabulary packs, import
  and export, Open dictionary and Show in Finder, the copy from another Mac, the unreachable folder), its form filling
  the section. The lists keep their 96 pt (D-50). Opening it still marks the added words seen and reloads the file.
- What stays in Settings: the word boost line and the two switches (words on screen, words from corrections) become a
  "Words" section of Settings → Dictation, because they are set once. Choose folder… and Use default folder join the
  folder line in Settings → General → Sync between Macs (#121), so the folder, which now holds synced settings too, is
  chosen in one place; the dictionary's folder line has Change…, which opens that section.
- "Open dictionary…" in the menu bar and the line about words added from corrections open the main window at
  Dictionary; the file stays one click away through the section's Open dictionary. Opening a section from the menu
  asks about an unsaved note first, as a click in the sidebar does.
- Settings has six panes. A last pane stored as "dictionary", or as its old index, opens General.

## D-87: A calm pill: pink while listening, a turning glow while rewriting (#161)
The owner decided on 2026-12-11 (in the design system, components DictationPill and Motion) and released it on
2026-12-12: the red light read as an alarm while you talk, and the style name while rewriting said nothing you need.
- Listening: a soft pink circle (16 %) with a pink microphone and a pink halo (40 %) that grows with the voice.
  On light glass the waveform pink reads at 2.4:1 against that circle, under the 3:1 a symbol needs, so the symbol
  and halo take a deeper pink there (3.8:1) and a deeper one still with Increase Contrast (4.9:1); the circle stays
  soft. Red stays only in the menu bar, where macOS shows its own microphone light too.
- Rewriting: indigo with one sparkle, the full 124 pt wave, no label, and a ring in the waveform colors that turns
  around the pill every 3 s. A ring, not a fill: the glass lets a fill through and the pill would glow all over.
  A translation (#65) looks the same, without its language name: you chose it with its own shortcut.
- Reduce Motion: the halo and the ring stand still; the states still differ by symbol and color (design.md 6.3).

## D-88: Short clips with English among your languages first without the context sentence (#114, part 2)

The owner chose A on #114 (2026-12-12): leave out the context sentence (D-13) for short clips when English is one of
your spoken languages, after checking that "Ja" and "Nein" still come out right. They didn't: without the sentence
"Ja" alone came out as "Yeah" from both voices (52 of 60 short German words and phrases right, against 55 with it). So
the sentence is left out only where it hurts:

- `SpeechContext.plainFirst`: with English among your languages and a context in another language, a clip under three
  seconds is first transcribed without the sentence. `SpeechContext.keepsPlain` keeps that result from three words on;
  one or two words go through the sentence as before.
- Measured with `scripts/test-mixed-language.sh` (variant "today", against "before") and `scripts/test-short-words.sh`
  (30 short German words and phrases from Anna and Eddy, 60 clips, `--languages de-CH,en`). "Ja" and "Nein" alone come
  out right now and before; without the sentence "Ja" became "Yeah". The five misses are the same before and now
  (Eddy's "Danke", "Bitte", "Morgen", "Klar", "Gerne"). Local CI checks "Ja" and "Nein" with English on
  (`scripts/test-transcription.sh`). The dictionary and sound-alias variants keep the sentence (`--context-only`), as
  measured for D-58.

| | English terms right | Under 3 s | German words changed | Short German words right | P90 added time |
|---|---|---|---|---|---|
| Before (always the sentence) | 47 of 63 | 7 of 12 | 1 of 13 | 55 of 60 | |
| Now | 49 of 63 | 9 of 12 | 1 of 13 | 55 of 60 | +5 ms |

- The cost is a second decoding of the short clip when the plain result has one or two words; a clip under three
  seconds decodes in well under 0.1 s. The +5 ms is the mixed set's, mostly clips of three words or more.
  `Murmeli transcribe --context-only` measures the old way.
- The owner left the choice to the agent's recommendation ("was auch immer du empfiehlst"); A as offered failed its
  own condition, so the three-word rule keeps A's gain without that loss.

## D-89: Replies, two more checks and a larger set; part 2 not built (#119)

The owner chose on 2026-12-12 to add the two checks D-65 pointed to and a larger set before part 2. `ReplyChecks`
(MurmeliKit) sends a reply back when it makes an offer of the message that the instruction doesn't (it speaks as the
sender, `RewriteCheck.Failure.senderRole`) or when it, or a sentence of it, is in the message's language instead of the
instruction's. `scripts/model-test/replies.json` has 48 lines (28 new, among them "role" lines where the message
offers something).

Result (`docs/model-test-2026-12-reply.md` section 5): 39 of 48 pasted, 9 sent back, all rightly; a fresh reader
found 5 to 7 serious errors among the pasted (13 to 18 %): the reply greets the user with the name the message used
for them, or reverses who does what ("ich nehme die Reparatur vor", "ship your order"). That misses #65's gate (no
serious error), so part 2, reading the selection in the app, is not built and nothing in the app changes. The checks
apply only when a message is given, which only the model test does.

## D-90: Settings open on General, no History page, wheel scrolling, words from corrections on (#182)
The owner's test of build 104: Settings opened on About, Settings → History only held a button to the history, a
settings page scrolled only by dragging its scroll bar, and words from corrections should be on.
- Settings open on General whenever the window opens from closed; an open window keeps its page; "About Murmeli" still
  opens About. The page used last is no longer stored (replaces that part of #157's window; the old `settings.lastPane`
  value stays unused in the defaults).
- The History settings page goes. "Keep dictations" is a pop-up menu at the bottom of the main window's History section
  (D-54, D-55); Export and Clear stay in its toolbar. The off state no longer sends you to Settings.
- Wheel and trackpad: each page's grouped form is a scroll view of its own, as tall as its content, inside the page's
  `PaneScrollView` (D-50), and it kept the wheel events it couldn't use. `SettingsWindow.sendEvent` decides at the start
  of a gesture where it goes: a list that can still scroll that way keeps it, otherwise the page scrolls; the rest of
  the gesture, momentum included, goes the same way. Rejected: every form scrolling itself (as the main window's
  sections do), which would drop D-50's page container and its checks; #181 rebuilds these pages and may replace the
  routing then. `demo check` sends a wheel event through the window on every tall page.
- Words from corrections (D-41) is on by default; D-49's "off by default" no longer holds for it. A stored choice, on
  or off, stays. What it reads and keeps is unchanged; SECURITY.md and the README say it is on by default.
- Settings sync (D-80) keeps the change time of each synced setting. A test build that synced words from corrections
  as off before this change keeps off until it is changed again, and a newer off from another Mac turns it off; no
  released version had the switch, so only test builds see this.

## D-91: A steady main window and a heatmap that keeps up (#184) → D-109: no toolbar to put back
The owner's test of build 104: the heatmap lagged under the pointer, the window jumped between sections, and a
dictionary table showed rows through its column header after scrolling.
- The heatmap kept the hovered date and searched every day for it, and each square compared itself with it, so one
  pointer move rebuilt all 371 squares and searched them again for each: about 100 ms (P99) per move with a year of
  statistics. The squares are now an equatable view that is only built again when the statistics change; the pointer
  sets a column and row, and one outline over the grid marks that square. `demo check` measures 100 moves to another
  day with a year of statistics and fails above 16 ms (P99), one frame.
- SwiftUI's toolbar bridging (`sceneBridgingOptions = [.toolbars]`) takes the window's toolbar away in a section
  without toolbar items (Dictionary, Statistics), so the title bar shrank and everything moved up. The window now
  watches its toolbar and puts an empty one back when it goes. Rejected: `.toolbar(.visible, for: .windowToolbar)` on
  the split view, which the bridging ignored. `demo check` fails when the content area or the toolbar changes from
  section to section.
- The rows in the column header did not show up in `demo check`, also not with enough words to scroll, on the code
  before this change; the most likely cause is the title bar shrinking over the table when the toolbar went. The check
  compares the header's pixels before and after scrolling each dictionary table and stays; the test build confirms it.
- Settings wheel check (D-90): a SwiftUI list moves for a synthetic wheel event only depending on where the real
  pointer is, so the list part of the check failed now and then, on main too. The window now hands a gesture over a
  list that can still scroll to the list the usual way, and the check holds what the window decides: the page stays
  put. That the list itself moves is checked by hand in the test build. The owner chose this over Murmeli scrolling
  lists itself, which would lose the trackpad's momentum and bounce in lists.

## D-92: Voice notes on by default, Notes without the shortcut (#185)
The owner wants voice notes on by default and to add notes by hand. Voice notes counted as on only when their
shortcut was set (D-42), and Notes in the main window showed "Voice notes are off" without it (D-79, #147 AC15).
- A new installation gets ⌥⇧N (`Shortcut.defaultNote`), saved once on the first launch through `SettingDefault`
  (D-20); an installation that never set the shortcut keeps it off, and a shortcut turned off (stored as empty data)
  stays off. The owner chose ⌥⇧N, although it then takes that key in every app for new users; Settings → Dictation
  changes or clears it.
- Notes lists the notes folder and New note writes one whatever the shortcut is; the "Voice notes are off" state and
  its two strings go. A chosen folder that is gone still disables New note.
- Documents: the owner chose asking at first use. Murmeli touches the notes folder only when you open Notes, save a
  first note, use Show notes folder or turn the shortcut on in Settings (D-42's folder made then stays); nothing at
  launch, also not with the shortcut set from the start, since that is not a change of the setting.
- The menu bar's note items still follow the shortcut; #183 rebuilds the menu.

## D-94: The menu bar icon is the marmot's head (#183)
The owner found D-73's icon crooked: the profile cut off at the bottom and the two whistle bars. A comparison of every
state on light and dark menu bars (`render-previews`) showed five options; the owner chose the head.
- The icon is the filled figure of D-69 (profile and ear) inside a circle around its head (`Marmot.menuBarFigure`, the
  view box 36, 22, 124 × 124 in the SVG's units), drawn at 16 pt, one color, a template image; the eye is cut out on
  Retina displays only. No bars, so the bars' one-pixel rule for displays without Retina goes.
- The badges stay as D-22 has them; their gap takes the shoulders' trailing side, never the eye (unit test).
- Rejected: the marmot cut out of a filled circle (the badge and its gap hid the face and bars in five of six states),
  the whole figure sitting (narrow, the badge took its body), the whole figure with two round sound waves, and keeping
  D-73's icon.

## D-93: Settings inside the main window (#181, part 1) → D-101
The owner wants one app window. D-54 had kept Settings as a window of its own as too big a change then; #181 splits
the work into four parts, this is the first: one window. Parts 2 to 4 (the row layout, the sidebar's light highlight
and history rows, the search) follow.
- `MainSection` gets the five settings pages after the app's four sections; the sidebar shows them as a second
  section under a thin line. The detail shows the same pages as before (`SettingsDetail` embeds
  `SettingsWindowController`'s page container), so D-50's page scrolling and D-90's mouse wheel routing stay; the main
  window is a `PagedWindow` for that.
- `SettingsWindowController` keeps its API: in the app, `present` shows the main window at the pane; Settings… opens
  General from closed or from another section and keeps a settings page shown (D-90); About Murmeli opens About; a
  permission grant brings the window back while it is open (D-19). Only the app's sections are kept as the last
  section, so "Open Murmeli…" after closing on a settings page opens the last app section.
- `demo check` still checks the pages in a window of their own (`SettingsWindowController` without `present`), page by
  page, and checks the settings in the main window separately: General from History, a pane asked for, kept on a
  settings page, General after closing, the page in the main window and scrolling with the wheel, no window of its
  own.
- The main window's minimum width grows to the sidebar's widest (210 pt) plus a settings page; the sidebar is at most
  210 pt.
- The page follows the title bar's height (the toolbar going and coming back, D-91) by watching the window's content
  layout rect. Change… for the dictionary's folder scrolls General to its end once the page is shown.
- Not moved: D-50's fit to a smaller screen runs for the main window when it is shown (`HostingWindowController`), not
  when it moves to another display; the pages scroll, so nothing is cut off. The README's screenshots of the main
  window and the settings are renewed with part 2, which changes the look again.

## D-95: Settings as rows, without boxes (#181, part 2) → D-108: controls of one look → D-111: column, help
The owner found the grouped form's boxed sections old-fashioned and described the rows to have instead.
- `SettingsPane` lays its sections out with `SettingsRowsStyle`, a `FormStyle` that takes the form apart with
  `ForEach(sections:)` (macOS 15): a bold heading, the rows between thin dividers, the footer, no box. Rows use
  `SettingsRowLabeledContent` (title in medium weight, control on the right, at most 260 pt) and `SettingsRowToggle`
  (a switch on the right). The panes themselves are unchanged, so every check of their content stays.
- The main window's Dictionary and Statistics use the same rows in a scroll view of their own (owner's decision on
  #181: one look in one window); their tables stay bordered tables.
- macOS 14 keeps the grouped form: it has no API to take sections apart. Rejected: hiding the grouped form's boxes
  (`listRowBackground`, `scrollContentBackground`), which left them drawn.
- D-70's departure (the grouped form's own row heights) no longer applies on macOS 15 and later.
- The README's pictures of the main window and Settings → Rewriting are rendered again (D-36).

## D-96: The sidebar draws its own rows, for a light selection (#181, part 3) → D-101 → D-109: no ring
The owner found the main window's solid indigo selection ugly and chose a light, rounded tint.
- A sidebar `List` draws its selection itself (a full accent fill with white text), and SwiftUI offers no way to turn
  that drawing off. The sidebar is now a column of plain buttons: the shown section gets `SidebarTint.opacity` (0.16) of
  the accent color behind it, its icon in the accent color, its title unchanged.
- What the list gave is rebuilt: the sidebar has the keyboard when the window opens (`defaultFocus`) and the arrow
  keys move through the sections, a focus ring on the selected row shows where they go, a click shows a section, and
  leaving Notes with an unsaved note still asks first (clicks and keys both go through `guardedSection`). `demo check`
  checks the tint, the click and the arrow keys on a freshly shown window and after a click; VoiceOver hears the shown
  row as selected (`.isSelected`), which no check can hear. With Increase Contrast the tint is stronger (0.3) and gets
  an edge in the accent color.
- Given up: type-to-select, Home and End, and the sidebar icon size of System Settings.
- Rejected: a tint on the list (keeps the white text on a light fill) and reaching into the list's table to turn off
  its highlight (depends on SwiftUI's private view tree).
- History rows (AC11): the report's text cut after its first word could not be reproduced at the window's smallest
  width with short, long and very long dictations. The text column now takes the row's width before anything else, and
  `demo check` measures every row's text width and height, at the window's size and at its smallest.

## D-97: The sidebar's search finds every setting by its row's title (#181, part 4) → D-101
The owner chose that the search finds every setting, not only the sidebar's nine names.
- `SettingsItem` lists each searchable row once: its title and section as the page shows them (the same localized
  strings, so no new translations and no second list per language), and its page. The row carries
  `.settingsItem(_:)`, an empty AppKit view behind it that the page finds, scrolls into view and lights up for a moment.
- Matching is pure, in MurmeliKit (`SettingsSearch`): every typed word in the title or the section, case and accents
  ignored, ß as ss. Rows that are not there on this Mac (translating before macOS 26) are not offered.
- `demo check` types every item's title in each language, clicks the result and checks that the page opened with the
  row in view, so an item whose row lost its marker fails. A row whose title changes while its item keeps the old one is
  not caught: both are the same localized string today, and the item names the row's literal next to it.
- On macOS 14 the pages keep the grouped form (D-95), whose own scroll view may keep the reveal from scrolling the
  page; the check runs on macOS 15 and later only, so this is untested there.
- The keyboard: Return opens the highlighted result (the first, or the one the arrow keys moved to); with nothing
  typed, the arrow keys in the field move through the sections. Esc clears the field, and closing the window empties it.
- A result chosen while Notes keeps an unsaved note does nothing to the page later: the row is revealed only once its
  page is shown, and a reveal waiting for another page is dropped.
- Not searched: the help texts and footnotes, and the History, Notes, Dictionary and Statistics sections' contents.

## D-98: The UI checks run on a stage beyond the displays (#190)
The owner was interrupted by `demo check`'s windows coming to the front and by Murmeli taking the keyboard.
- `WindowStage` (next to `WindowFront`) is where windows go and how the app activates. In the app it is the window's
  screen and a real activation. `demo check` sets a stage the size of the main screen's visible part, 400 pt beyond the
  right edge of every display, activations are only counted, and the check's app may not activate at all
  (`.prohibited`): macOS itself activated it now and then while it showed a window, a system event no seam reaches. Centering, D-50's fitting (`fit`, `fitToScreen`) and
  AppKit's own constraint (`PagedWindow`, and the check's `StagedWindow` for its stand-in windows) keep to the stage.
- The menu bar icon of the menu checks is built and taken out of the menu bar again (not hidden: AppKit would keep a
  hidden state in the app's defaults, where the installed app keeps its icon's); the meeting reminder
  never takes the keys there; a help popover, which AppKit keeps on a display next to its button, is drawn transparent
  and lets clicks through.
- Proof inside the check: it fails when Murmeli becomes the active app, or when any of its windows that is visible and
  not transparent touches a display, also behind another app's window (sampled every 50 ms, named with the check that
  showed it). Known moment left: the minimize step of the screen-text checks animates into the Dock (they run only
  with Accessibility). The permission grants check that the app asked
  once to activate, in place of the activation itself.
- Clicks, wheel steps and keys already went to the windows directly, so nothing else changed.
- The screen-text checks (#37) need Accessibility for the build and are skipped without it; if they run and need a
  moment on screen, the owner chose to keep them in every merge run with that moment (option A on #190). Not measured
  yet, since this Mac's check build has no Accessibility.
- Rejected: a virtual machine (no Neural Engine, and the release checks need real keys) and transparent windows for
  everything (popovers and panels are windows of their own, and a transparent window still sits under the pointer).

## D-99: A tidier menu bar menu (#183, part 2)
The owner found the menu cluttered: up to ten entries in one block. With settings in the main window (#181) the menu
groups what is used often and leaves to the window what it already has.
- Groups, between separator lines: the statistics; status, shortcut hints and an update found; Start dictation, Copy
  last dictation, History; Record meeting…, Transcribe file…, Open last note; the words added from corrections, Open
  Murmeli…, Settings…; Quit. Up to 13 entries instead of 17.
- Out of the menu: Show notes folder (Notes, Settings → Dictation), Open dictionary… (the main window's Dictionary, also
  through the words added from corrections), How Murmeli works and Check for updates… (Settings → About). "Update to
  version …" stays once an update was found.
- This replaces D-54's "the menu keeps everything it had" and D-86's Open dictionary… entry; the link to how Murmeli
  works from #17 stays in About. `demo check` checks the entries and their groups in order and that the removed ones
  are gone.


## D-100: The UI checks hold off App Nap; the meeting hint uses the current clock (#192)
One UI check run in Italian missed the meeting's silence hint: the hint was tested against the clock of the tick
before (so a 1 s hint came at 1.5 to 2 s of a 3 s wait), and the check's timers can be deferred while its windows sit
on the unseen stage (D-98), where macOS may put the app into App Nap.
- `MeetingSession.tick()` moves the clock before it drains the sources, so the hint comes on the first tick at or after
  its time (30 s in the app, as D-82 says, instead of up to 30.5 s). Pause and Stop keep their order.
- `demo check` holds a user-initiated, latency-critical activity for its whole run, as the rewriting test session does,
  so no timer or wait of a check is deferred.
- The silence check's failure names the meeting clock, so a recurrence shows whether the clock stalled or the hint
  logic failed. Its 1 s hint and 3 s wait stay as they are.

## D-101: Settings as their own view of the main window; the section's name as the title (#197) → D-109: the title
The owner found the settings mixed into the app's sidebar on a grey background, and the window title "Murmeli" cut off
against the sidebar (test build 113). The design system (2026-12-13, approved by the owner) draws the settings as their
own view of the one window.
- The view is derived, not stored: the window shows the settings whenever the shown section is a settings page. The
  app's sidebar has its four sections and Settings at the bottom; the settings' sidebar has "‹ Murmeli", the search
  (D-97's matching unchanged, now only here) and the five pages. Back goes to the app section used last, which D-90
  already keeps. The arrows move within the shown sidebar only. One window, one Dock icon (D-76).
- The title: an app section's name, set on the window on every change and every show; the settings hide the title
  and make the title bar transparent, as the standalone Settings window did, so the white page reaches the top.
- The cut-off title came from the toolbar D-91 puts back for sections without toolbar items: a bare toolbar without
  the sidebar's tracking separator lays the title out over the sidebar. The toolbar put back now offers that separator.
- This replaces D-93's "settings as rows of the main sidebar", D-96's arrows over nine rows and D-97's place of the
  search. `demo check` checks the title per section and its place right of the sidebar at the window's smallest size,
  the two sidebars, the way back by button, Esc and ⌘[, Esc clearing a search first, and that no second window opens.

## D-102: Statistics as the design system's component; four periods; the typing speed in General (#203) → D-109: its header and ground → D-126: the bar's mark
The owner found the Statistics page old-fashioned (test build 113) and approved the design system's Statistics
component (2026-12-13). Its "Day N with Murmeli" line sits quietly above the tiles (owner's decision on #203).
- Four periods instead of D-23's six: 7 days, 30 days, Year and All (All still only after more than a year). Never
  stored, so nothing migrates.
- The words tile compares with the same number of days right before the period, in whole percent, only when that
  whole period lies on or after the first dictation, so a new user never sees a full period set against a part of
  one; otherwise it names the period's dictations. Computed from the kept counts; nothing new is stored.
- The words per day are bars drawn at once with an outline and a line for the bar pointed at, as the heatmap (D-91),
  so pointing stays within one frame. Past 366 days, All shows one bar per week, ending today, so a bar stays wide
  enough to point at.
- The page has its own width rather than the settings pages' (D-95), so the four tiles fit one row at the window's
  default size; below 560 pt of content they go two by two.
- The typing speed moves to Settings → General → Behavior (D-23 had it on Statistics) and is found by the search;
  it still syncs (D-80). Reset statistics… sits in a bottom bar and asks as before.
- `demo check` checks the period control only in Statistics, the tiles in one row and two by two, nothing wider than
  the page, the bars' hover within 16 ms (P99) and the empty page with the period control and Reset disabled.

## D-103: Translation into German, French and Italian too, under Languages; ⌥⇧T suggested (#201)
The owner asked for more target languages, for translation under Languages and for another default shortcut than a
tap of right ⌘ (test build 113). This is the decision D-52 left to the owner.
- Targets: English, German, French and Italian, English first so an unknown stored target reads as English. Their 9
  pairs were already measured in `scripts/test-translation.sh` against the baseline, which Local CI merge runs; the
  known gaps of D-52 (one or two serious errors in twenty into these languages, German results that mix "du" and
  "Sie") stay and the README says so.
- Spanish, which the issue asks for too, is not offered yet: the check has no Spanish word lists or time reader, and
  its four pairs can't be measured on the test Mac until their language packs are installed. It stays open on #201.
- "Translate into" and "Download…" sit in Settings → Languages, after "Languages you speak"; the translate shortcut
  stays among the shortcuts in Settings → Dictation. The search finds "Translate into" on Languages.
- The suggested shortcut is ⌥⇧T (17 is T on QWERTY and QWERTZ): a combination like the other suggested ones, so it
  clashes with no ⌘ shortcut and needs no Accessibility access. A shortcut set before, right ⌘ included, stays;
  right ⌘ can still be recorded. While set, ⌥⇧T no longer types its character ("Î" on Swiss layouts, "˝" on German),
  the same trade-off as ⌥⇧V and ⌥⇧S.
- `demo check` looks for the translation section on Languages and on no other page.

## D-104: Read aloud with the most natural voice, a choice per language and a speed (#202)
The owner found the reading voice robotic and asked for a natural voice, a choice of voice and of speed (test build 113).
- Without a choice the voice is picked in MurmeliKit (`ReadAloud.voice`): Premium, then Enhanced (a Siri voice, should macOS ever offer one
  to apps, counts as the best of its quality), then within plain voices the fuller files (compact before super-compact, the old
  synthesized ones last); among equals the Mac's region, then the text's region, then the language's home region.
  Novelty voices are never offered or picked.
- A voice is chosen per base language ("de" covers de-CH and de-DE), in Settings → Languages → Read aloud, one row per
  spoken language that has a voice on this Mac. A chosen voice that is gone (removed in System Settings, or synced from
  another Mac) reads with the automatic pick and the choice is kept.
- Speed: `AVSpeechUtterance.rate` from 0.35 to 0.65 in steps of 0.05, 0.5 (the system's normal, today's speed) in the
  middle.
- The voice list is read again when macOS reports a voice added or removed, in the speaker and on the page; a voice
  gone since gives way to a voice of the text's language, never to the system's default in another language.
- Both sync (D-80). The log names the voice identifier and the rate, never the text.
- Murmeli downloads no voice: Get voices… opens System Settings → Accessibility → Spoken Content, where macOS downloads
  its own Enhanced and Premium voices for free, shown only while a spoken language has only plain voices. The link is
  a System Settings anchor that can't be checked unseen; it is listed under "What to try".
- Picking a voice plays its sample (as System Settings does), so each can be heard before it is kept; the play button
  plays the shown one again. A sample plays on its own synthesizer (`VoicePreview`) and stops a reading first; a
  reading, a dictation, another pick or leaving the page stops it.
- `demo check` checks that Languages shows one voice row per spoken language with a voice and the hint only when a
  language has plain voices only.

## D-105: The Dictionary as one table (#198, part 1) → D-110: a new row's place
The owner found the Dictionary dated, with about three entries visible at a time (test build 113), and approved the
design system's Word list. Changes D-50's and D-86's 96 pt lists, D-95's "tables stay bordered tables" for the
Dictionary, and D-57's import and export pull-down; D-67 gains a second AppKit table.
- One `NSTableView` with its own delegate (`DictionaryTable`, as `NotesTable`, D-67), so a long dictionary scrolls
  without SwiftUI's reentrant-table warning: 30 pt rows, horizontal hairlines, no border, no alternating rows, sortable
  columns, several rows selected.
- Editing in place: double-click or Return; the cells are editable only during such an edit, so a click into a
  selected row starts none. The table doesn't reload while a field is edited, a new row is pending or a snippet's text
  is open; the rows that came meanwhile show once it ends. A refused entry keeps what was typed and says why in a
  popover at the row (and to VoiceOver). A snippet's text, which may have several lines, is edited in a popover at its
  row (owner's decision). `DictionaryEditor`'s sheets are gone.
- Delete removes the selected rows in one write (`DictionaryFile.remove(_:)`, every spelling of a word included);
  undo puts them back after the line they followed, skipping any entry that is there again (`restore`), so an edit in
  a text editor meanwhile neither duplicates nor scatters them. The undo steps are the table's and are removed when it
  goes, so ⌘Z in Notes or a settings field never undoes a dictionary delete.
- Search: case and accents ignored (`DictionarySearch`), the system's "No results" when nothing matches; + clears it.
- Words, Replacements and Snippets sit on a slim bar above the table: in the toolbar, next to + and the search, they
  went into the toolbar's overflow menu at the window's smallest size (measured by `demo check`). The choice is kept in
  `MainWindowModel` while Murmeli runs.
- The other Mac's copy and an unreachable folder or a read-only file (`DictionaryStore.isReadOnly`, worked out on each
  reload) show as a line above the table; adding, editing, deleting and importing are off meanwhile.
- Owner's decisions: packs, Open dictionary and Show in Finder in a "…" menu in the bottom bar; the folder line goes
  (the folder is chosen in Settings → General, #200); empty Replacements and Snippets have their own text and button;
  Return edits the selected row and saves it, + adds.
- A new replacement needs its second field: Return in "When the model writes" goes on to "Write instead", whose
  placeholder says that leaving it empty removes the words, so no rule that deletes a word is saved by accident. A
  rule that removes words shows "removes the words", line breaks and tabs as ↵ and ⇥. The replacements' explanation
  moved from the old footer into their info button (`HelpTopic.replacements`).
- `PreviewRenderer` draws the Dictionary in a window of fixed size, since a table has no height of its own.

## D-106: Notes like a notebook (#199, part a)

The owner wanted notes that work like a notebook app on the Mac (#199) and decided: the first line is the title, in the
list and the file name, renamed when you leave the note; Markdown styled while typing, signs kept and dimmed; a note
changed elsewhere while you typed keeps both, yours as a new note next to it. This supersedes D-79's edit mode and
model-written title for typed notes, and D-54's "no note's text is read".

- `NoteDetailModel` has no edit mode: the selected note loads into the editor; a save runs 1 s after typing stops and
  at once on leaving (another note, section, window close, quit). Saves are written on the main thread: a note is a
  small file written atomically, and a background write would need leaving to wait for it. Only a failed save asks
  before leaving ("Stay", "Leave anyway"), so typed text is never dropped silently.
- A new note gets its file with its first non-empty text, through `NoteStore.write` (never over a file).
- Renaming happens on leaving, not on every save, so autosave never renames a file after its first letters. The date
  and time stay; a taken name gets ` 2`, ` 3`; a note a running meeting writes is not renamed (#112). The pure parts
  (`VoiceNote.title(ofText:)`, `preview(ofText:)`, `titleMatches`, `fileName(keepingDateOf:)`) are in MurmeliKit.
- New voice notes start with their title as the first line (`VoiceNote.withTitleLine`), so list and Finder agree; D-42's
  file holds that line and the text.
- The list reads each note's first kilobyte off the main thread for its title and preview, kept by modification date;
  a search reads the texts off the main thread. Neither is logged or stored.
- A conflict is decided at save time: a file whose date or text changed since it was read keeps that version and the
  typed text goes into a new note next to it, with a line saying so. A file deleted elsewhere is not written again; the
  text stays to copy.
- Markdown is styled in the editor itself (`NoteStyler`): line by line, only the paragraphs an edit touched plus the
  first line, so a 100,000-character note stays responsive. The first line is shown as a title.
- Delete moves notes to the Trash (`FileManager.trashItem`); the demo replaces it with removing its throwaway files.
- Dictate into this note (part b): `DictationController.dictateIntoNote` starts a voice note's dictation (its notices for
  microphone, model and a meeting, its pill and Esc) whose transcript goes to a callback instead of a file: at the
  editor's cursor as one undo step, fitted to the sentence as a paste is (`VoiceNote.insertion` with `SentenceStart` and
  `SentenceFit`, D-38), then saved like typing. It is put in as
  dictated (no notes style, no title), never pasted, never on the clipboard, in the history or "Paste last dictation",
  and counted in the statistics. Nothing is pasted, so it needs no Accessibility, as a voice note doesn't. A note left
  while it is dictated into gets the text at the end of its file; a new note left empty, or one renamed or being
  written meanwhile, gets a note of its own; a write that fails puts the text into the note shown, so it is never lost.

## D-107: One Murmeli folder (#200)

The dictionary, the voice notes and the synced settings had three folder choices on two pages (D-25, D-42, D-80, D-86).
The owner wanted one folder, chosen once at the top of Settings → General, and decided: nothing moves except on a click
("Move into the Murmeli folder…", with a warning about other Macs), and macOS asks for Documents in the setup assistant
and when moving; declined, the dictionary stays in Murmeli's own folder and General says so. This changes D-15, D-25,
D-42, D-80, D-86 and D-92 for their folders.

- `MurmeliFolder` (MurmeliKit) is the layout: `<root>/Dictionary`, `Notes`, `Settings`, default `Documents/Murmeli`. The
  setting `murmeliFolder` stays nil until a folder is chosen or moved into; an installation from before keeps
  `dictionaryFolder` and `notesFolder` exactly as they were until then. A Murmeli folder sets both keys to its subfolders,
  so the dictionary, notes and meeting code paths stay as they are.
- The move (`MurmeliFolderModel.use`): folders made off the main thread (the Documents question comes here); the
  dictionary through `DictionaryStore.choose` (D-25: a folder that has one uses it as it is, else a copy), and only if
  that worked do the notes and the sync file follow. The dictionary is copied, not moved: the file in Murmeli's own folder
  stays the fallback while a folder can't be reached (D-25), and a Mac still on an older version keeps a working file.
  Notes (`.md` only) and this Mac's settings file are moved: renamed on the same disk, across disks copied, compared and
  the original to the Trash; never over a file (` 2`). This Mac's file is never put next to a copy of its own, since a
  numbered name would read as another Mac. What could not be moved stays and is named. A running meeting holds the move.
- Settings sync works with any Murmeli folder (also the default) and reads and writes `Settings/`, watched on its own;
  before one is chosen it works as D-80 did.
- The setup assistant's folder step makes `Documents/Murmeli` when it shows, so macOS asks next to the explanation,
  and uses it without moving anything: notes an earlier installation left (or another Mac on an older version still
  uses) move only on a click. `demo check` and the preview renderer give it no folder model, so checks never touch
  Documents. Declined, General says so with Open System Settings.
- "Move into the Murmeli folder…" proposes a shared dictionary folder from before as the Murmeli folder, so Macs that
  share it keep sharing; else `Documents/Murmeli`. A move refuses while a meeting is recorded or still saved, while the
  dictionary or a chosen notes folder can't be reached (nothing may stay behind with a template in use), and for a root
  as broad as home, Documents or Desktop. The note being typed in is saved and let go first.
- The Voice notes folder rows in Settings → Dictation and the old sync section's folder rows are gone; the settings
  search finds "Folder" in "Murmeli folder". The test session clears `murmeliFolder`, and the owner-data check covers it.

## D-108: One look for every control (#213) → D-128: rows', settings' and pop-ups' menus
The owner found the app inconsistent and the settings dated, and approved a revised design system with new screens. macOS's
default controls next to each other were the cause: gray bezels, checkboxes next to switches, several text sizes, and a
focus ring on the sidebar after every click. Changes D-70 and D-95 (the system's controls in their default look) and D-96
(when the sidebar's ring shows).

- Native behavior, Murmeli's look: the controls stay macOS's underneath and one set of styles draws them
  (`Sources/Murmeli/UI/Style`, `docs/design.md` 4.1.1). A button, switch or field takes a SwiftUI style; a pop-up menu is a
  real `NSPopUpButton` that draws nothing, over a drawn surface, so its menu, type to select, check mark and VoiceOver are
  the system's. The segments are one stop for Tab, moved with the arrows, and a segmented control for VoiceOver.
- The colors are in code (`DesignColor`, MurmeliKit), not in the asset catalog: a unit test computes the contrast of every
  text and ground pair, and a personal accent color has to be adjusted at run time. Only `AccentColor` stays in the
  catalog, with the values under white text, because macOS draws menus and alerts with it; the same test holds it to them.
- One root modifier (`murmeliLook()`) per hosted view, inside its `body`: nothing set on the main window reaches a settings
  page or a popover, each of which is its own `NSHostingController`, and `NotesView` finds the main window by its view's
  type. It sets one text color only: a second one would also color macOS's separators.
- Focus ring only for the keyboard (`LastInput`, `KeyboardUse`): AppKit and SwiftUI have no such state on macOS, so the last
  key or click decides. `PagedWindow.sendEvent` reports too, since an event monitor doesn't see what the UI checks send.
- A selected row of the two AppKit tables draws the light accent itself (`LookRowView`): macOS's full accent fill only turns
  its own label colors light, so text in the design system's colors would be unreadable on it. The rest of the tables' look
  is #214's, the rules' lists in Settings → Rewriting are #215's.
- A unit test reads the views' source and refuses macOS's control looks, bare pickers, text styles and system colors
  outside the shared styles, with a short list of exceptions: menus, the pill and text on the meeting cards' glass.
- Tab through buttons and switches needs "Keyboard navigation" in System Settings, which SwiftUI reads past the process's
  own defaults, so `demo check` tries it only on a Mac that has it on; else it is tried by hand, as is VoiceOver. The pop-up's
  menu is Murmeli's since #249 (D-128) and is opened on the stage.
- Looked at on macOS 26 and later only; macOS 14 and 15 get the same styles, not looked at.

## D-109: Two flat columns and one header for every page (#214, part 1) → D-126: the tiles' symbol
The owner found the window inconsistent: a gray title bar over a white page, buttons in a toolbar on one page and in a bottom
bar on the next, and a violet border on the sidebar's row after a click. Changes D-91 (the toolbar put back), D-96 (the
ring), D-101 (the section's name as the window's title), D-102 (the period in the toolbar, filled tiles), and where D-90,
D-105 and D-106 put their buttons.

- The sidebar and the page are an `HStack` on their own grounds instead of `NavigationSplitView`: macOS draws its sidebar as a
  see-through panel that changes with the desktop picture, and nothing put behind the rows hides that. Given up with it: hiding
  the sidebar, which can't go because the window's buttons sit in it, and dragging its width.
- The window keeps one empty unified toolbar, set once. It puts the window's buttons in the middle of the sidebar's first 52 pt.
  Tried first in a throwaway window: clicks on a control that starts 28 pt from the top reach it through the clear title
  bar, at its upper edge too. Nothing SwiftUI declares goes into a toolbar any more, so nothing is taken away or put back
  between sections. In full screen the toolbar hides itself, or it would stay as a bar over the page.
- The title is never drawn but always set: VoiceOver and the Window menu name the window by its section.
- `PageHeader` is one view for all four pages, with the page's name as a heading for VoiceOver. Its empty parts move the
  window through an `NSView` that calls `performDrag` (`WindowDragGesture` needs macOS 15) and does on a double-click what
  System Settings says.
- What you rarely need went into a … menu (Export history…, Clear history…, Import…, Export…, the packs, the file), what you
  always need stays in view. Nothing was removed, and what can't act is off, not missing.
- The row chosen with the arrow keys has a stronger ground instead of a ring (`RowGround`, MurmeliKit). A window that was
  closed opens with the light one, whatever key was pressed before.
- The arrow keys walk through all of the settings' pages: changing the page took the keyboard from the sidebar after the first one,
  because the page that went away was asked to give it up even when it didn't have it.
- A window's smallest size is the one it was given, also for SwiftUI (`HostingWindowController`): a page with a wrapped text, such as
  "Nothing found", asked for the height it needs without any width, and the window grew past the screen while you searched.
- In the header macOS takes a click beside a field's text for moving the window, so the field's own edge takes it (`FieldEdge`).
- `demo check` clicks the header through the title bar, compares every page's title and the window's buttons, and reads the
  drawn grounds; dragging with the real pointer and full screen are tried by hand.

## D-110: One selection, new rows at the top, one empty page (#214, part 2) → D-120: a note's lines and the list's width
Changes D-105 (a new row at the end) and D-108 (the tables' selection without hover or keyboard ground).

- `LookRowView` takes its ground from `RowGround`, the same function as the sidebar, so a row chosen with the arrow keys looks
  the same everywhere. It draws the line under itself: the table's own grid can't start at the text's edge and goes on below the
  last row. `LookHeaderView` draws the column titles; sorting and resizing stay macOS's.
- A new word's row opens at the top. At the end it was out of sight of the button that added it in a long list, and with a
  sorted table "the end" is no place a word belongs to anyway; once saved it moves to where the order puts it. Return opens
  the next one, so several words go in without the pointer; Return in an empty one ends it.
- A click into another row while a word is being typed saves the word and chooses the clicked row. The new row goes only once the
  click is over (`PagedWindow.afterClick`): the table looks up the clicked row after the typing has ended, and the rows had
  already moved up by one. A refused entry keeps its row and its text, also when Add word is pressed.
- `demo check` hands a click's release to the window itself, right after the press. Newer macOS versions choose a row through a click gesture and
  end it as soon as the app looks for its next event while no real button is down, so a release left in the queue now and then came too late and
  the table waited for another one. Only made-up clicks are concerned.
- The correction mark is words ("From your corrections") instead of a sparkle: the symbol said nothing without its tooltip and
  stands for AI elsewhere. In a narrow column the pill is cut before the word.
- `EmptyPage` replaces `ContentUnavailableView`, whose button and type can't be the app's own. Where a page is empty the
  header's button is a normal one, so there is one main button.
- A note's line is at most 470 pt wide, about 66 characters: the text container has its own width instead of the view's.
- The list beside a note is 260 pt wide and no longer dragged wider: `HSplitView` gave it more than half of a small window.

## D-111: Settings in a column, with short help (#215, part 1) → D-121: the rows start under the title
The owner found the settings long and dated. Changes D-70 (the page's title and width), D-95 (footnotes under a section) and
D-35 (an info button on five settings only).

- Every fact that stood under a section is still on its page: what you need to decide is the setting's help, at most two
  lines, the rest is behind an info button, with its sentences unchanged. `demo check` measures the lines in every language.
- The page's name is the app's `PageHeader`, drawn by `PageContainer` above the scrolling page, so it has the same place as on
  History and stays in view. The pages keep their own AppKit scroll view (D-50, D-90).
- The column follows the window's width, so text wraps differently while you resize. A page measures itself at the width it
  has and without a height offered; offered its old height, SwiftUI cuts the text and reports the old height again.
- About says what the last check found from Sparkle's own answers, only for checks since Murmeli started: an older one can't
  be told, and "up to date" must be true. A newer version that needs a newer macOS isn't "up to date" either. Sparkle's
  windows stay as they are. The update test keeps its own delegate.
- Remove model… asks first, the only deletion in the settings that costs a 2.7 GB download to take back.
- "Change…" from the Dictionary to General's end is gone with its checks: the folder is the first section since D-107.
- macOS 14 keeps the grouped form with the same texts, not looked at.

## D-112: Lists in the settings as long as their entries (#215, part 2)
Two bordered lists of six rows scrolled inside a page that scrolls itself, with + and − under them. Replaces the six rows of #198,
and with them the helpers that scrolled a SwiftUI list's hidden table.

- `ListTable` is plain stacks. A page with 30 rules gets longer; nothing scrolls inside it, so the mouse wheel needs no rule
  for lists on these pages any more (D-90 keeps it for macOS 14's form), and the table warning of D-67 can't come back.
- "All languages" is an entry of Add language. It was reachable only by removing every language, which the last row's Remove no
  longer allows.
- Add app offers the installed apps, not only the running ones: an app you want a rule for is often closed. The applications
  folders are read when the page shows, off the main thread, names and bundle IDs only, never stored (`SECURITY.md`).
- A row takes the keyboard on a click or with Tab, so the Delete key has a row to act on; its ground is the one of every chosen
  row (D-109). The click is on a button over the row's icon and name: SwiftUI gives a focusable view the focus by click only
  while "Keyboard navigation" is on, and a tap gesture did not fire on the made-up clicks of `demo check`. The style and …
  keep their click.

## D-113: A shortcut is one field (#215, part 3)
Each shortcut had a button, an undo arrow and an x, shown or not, so the fields ended at different edges and the small buttons
said nothing. Now there is only the field; its menu has the three actions by name.

- The standard shortcut goes through the same check as a typed one: it was set even when another row had it.
- The line under the name says the most urgent thing: what to press, why it was refused, that another app has it, that a single
  key needs Accessibility access (with Allow…), else what the shortcut does.
- The field and its row are one type for all six shortcuts (`ShortcutRow` by role), so a new shortcut is one case.
- A refusal's line holds until any shortcut changes; then the row says what is true now (another app has it, a single key needs
  Accessibility access, or what it does).
- The menu's three actions are reached by right-click and VoiceOver's actions. From the keyboard alone the standard shortcut is
  typed like any other and ⌫ removes one while recording; the one-step reset of the old Default button is gone.
- Translate, shown only from macOS 26, takes no part in the duplicate check before it: a refusal would name a row that isn't
  there.

## D-114: Delete at once, with Undo (#216, part 1)
Deleting asked nothing and said nothing, and only the Dictionary had ⌘Z. Extends D-105 (undo in the Dictionary) and D-106 (notes go to the
Trash).

- The message's button and ⌘Z run the same step, and the button takes its step out of the window's undo manager, so a delete never
  comes back twice. Every page has its own steps; they go when you leave it or close the window, as D-105 had it, so ⌘Z in Notes never
  brings back a dictation.
- Nothing waits for the 8 seconds: a dictation is out of `History.json` at once and comes back from memory. Quitting waits for that
  write, so a dictation deleted right before is really gone. Clear history and "Don't keep" drop the steps too.
- A note goes to the Trash and is moved back. macOS protects the Trash, and iCloud Drive and other disks have their own, so its
  text and dates are kept in memory until you leave Notes, and the file is written anew when it can't be moved back; then a copy stays
  in the Trash. Never over a file: a taken name gets ` 2`. Only the text of a note on this Mac is kept: reading one iCloud Drive
  hasn't downloaded would hold the window until it has. A note gone from the Trash (emptied, or put back in Finder) is not written
  anew, so a note deleted for good stays gone and one put back is not there twice. ⇧⌘Z deletes the notes where Undo put them, a
  ` 2` included. A note changed elsewhere while you typed isn't saved before its delete, which would leave a new note behind.
- A word comes back with its count, its date and its "From your corrections". Deleting such a word in any way keeps Murmeli from
  adding it again for 30 days (D-41 did so only for the x beside it); Undo takes that back too. A word you added again by hand
  meanwhile stays as it is, without the deleted one's counts and mark. Quitting waits for the corrections' last write.
- In the settings only the removed entry returns, to its place, not the list as it was: another Mac may have changed it
  meanwhile (D-80).
- `UndoMessageClock` holds the time rule, so the pauses are unit tests. The message also stays while VoiceOver is on it, and in the
  settings it takes clicks only on itself, not in the strip around it.
- Saving a note keeps the date it was created: the atomic write is a new file, which had the time of the save, so a note
  brought back after its last words were saved had another date.
- `demo check` asks whether ⌘Z brings something back, not whether the undo manager has an action: it runs as one long event, in
  which the window's first undo group stays open.

## D-115: One menu, one … button and the same keys in every list (#216, part 2) → D-128: Murmeli's own menu
Right-clicks did something in some lists only, and the ways to delete differed from page to page. Changes D-105 (the x beside a word from
corrections is gone: Delete does the same) and D-106 (the notes' menu).

- A row's actions are one list (`RowAction`). The right-click menu, the … button and VoiceOver's actions are made from it, so
  they can't drift apart.
- It is an `NSMenu` also for the SwiftUI rows: their text can be marked, and a right-click on it would show macOS's text
  menu. A view over the row takes right-clicks and Control-clicks only and lets every other click through.
- The menu shows Return, ⌘C and Delete but doesn't listen to them: the list that has the keyboard does, so a menu never deletes while
  you type elsewhere.
- The History keeps its own rows (D-67) and gets a chosen row of its own. `HistorySelection` says which one is next and which one after a
  delete.
- A note's menu has no Open: a double-click and Return open it in its app, and a click shows it in Murmeli.
- The menu, its keys and VoiceOver's actions act on the entries they were made for, looked for when they run, never on a row number:
  a right-click ends the new row in the Dictionary, which takes that row away and moves every row up.
- A row tells a click, marked text (a drag, a double or a triple click) and a right-click apart. A click chooses the row and gives
  its list the keyboard; marked text keeps ⌘C and Delete for itself; a right-click chooses the row and leaves the keyboard where it
  was, so Delete after the menu closes doesn't delete while you type in the search. A mouse-up that a control tracking the mouse
  kept from the app is waited for only until the next mouse-down.
- Copy is off for a replacement that removes words, which writes nothing, and "Copied" never covers a message with Undo. The
  menu's Share shares the open note as typed, as the Share button does.
- `demo check` clicks the History's rows through the app's event queue: only events the app hands out itself reach the mouse-up
  watch. ⌘C isn't checked there, as it goes through the Edit menu, which the checks don't have.

## D-116: Every action has its standard shortcut on a new installation (#234)
Paste last dictation, Translate and Read aloud started empty (#76, D-52, D-72), so a new user found three rows without a
shortcut and didn't know why. Extends D-92 (voice notes) to the three.

- A new installation gets ⌥⇧V, ⌥⇧T and ⌥⇧S, saved once, like ⌥⇧N for voice notes. An installation from before that never set
  them keeps them off: an update never takes keys another app may use now (the owner's decision on #234: new installations
  only). A shortcut turned off stays off, one set stays.
- Translate is stored on macOS 14 and 15 too, but its row is hidden and nothing registers it there (D-113); after an upgrade to
  macOS 26 it works.
- Test sessions set Paste last dictation off, as they replace every other shortcut, so a test build never takes the installed
  copy's ⌥⇧V.

## D-117: The meeting reminder takes its content's size and says one line (#225) → D-164: one row that names the app
The reminder sat in a fixed 440 × 220 pt panel while its card needs about 500 × 320 pt, so it was cut on every side, and it
said in four places what the title already says.

- The panel takes its content's size (the hosting view's default sizing), so no language, state or error cuts it again. A size
  change keeps the panel's top centre, which the first placement sets and a drag moves, and `HostingWindowController.fit`
  keeps it inside the screen's visible part (D-50).
- Besides its title, pop-up, switch and buttons the card says one line, "In some places everyone has to agree first." (the
  owner's decision on #225). What is recorded as Me and Others and where the transcript goes stays in the README and the bar's
  notices; before macOS 14.2 the reason the app's sound can't be recorded is the pop-up's help and, after Start, the bar's notice.
- The speaker switch's caption is shown only while the model is not there: its size before the download (which keeps turning the
  switch on the confirmation of D-83), the download, or a failure.
- Rejected: a fixed larger panel; any longer translation or a start error would cut it again.

## D-118: Delete and Remove in the menu's own colors (#236) → D-128: replaced
Changes D-115 (the last item red). On macOS 27 a menu item whose title changes while the pointer is on it is not drawn again,
so the red Remove stayed red on the accent color and couldn't be read; the owner's decision on #236 was to drop the red if it
can't stay readable.

- Delete and Remove stay the last item, behind a divider, with their key shown; their title is the menu's own text in every
  state, as in macOS's own menus. Nothing in a row menu changes while it tracks the pointer.
- The Dictionary's … menu is a row menu too (`RowMenu`, opened by `RowMoreButton`): SwiftUI drew the pack's switch inside a
  section as a gray line plus an empty row. A pack is one item with a checkmark under the section title "Vocabulary packs"
  (`RowAction.isChecked`, `RowAction.header`). VoiceOver's actions leave the title out.
- `demo check` reads the menu through `RowMenuHooks`, since an open menu tracks the mouse until it closes (D-98); while it
  records, the pack's sheet isn't shown (it would take its window onto a display): the check reads which pack would ask.
- Rejected: a menu item with a view of its own, which could draw red text only at rest but loses macOS's own highlight, keys and
  VoiceOver.

## D-119: The meeting reminder appears by itself when a call starts (#226) → D-135: the watch also runs while a meeting records an app → D-163: only in meeting apps or with a camera on → D-164: the watch also runs for the menu's reminder
Adds a second way to D-82's reminder; D-82's rule stays: a reminder before every start, nothing records before Start recording.
The owner's decisions on #226: on by default with a switch in Settings → General, and the card itself appears, with the call's
app chosen.

- A call is an app whose processes have run Core Audio's microphone input and sound output together for four seconds
  (`CallDetector`, MurmeliKit): a short sound or a voice message is shorter, an app that only listens never counts, nor does
  Murmeli's own microphone. Helper processes count for their app as for the tap (`MeetingApps`), so a call in Safari, played by
  WebKit's shared processes, is never offered.
- `CallWatcher` asks Core Audio every two seconds, off the main thread (D-31), only from macOS 14.2 on and only while the switch
  is on: the running apps, the process list and two flags and the bundle ID per process, never sound, no permission. Which
  app is in a call stays in memory only while it uses the microphone; nothing is written, logged or sent. A timer, not a listener per process: one listener for each process object, added and removed as
  processes come and go, is more code for the same answer, and about 30 objects read every two seconds cost nothing noticeable.
- The offered reminder leaves the keys to the call (Return and Esc stay there), goes away when the app lets go of the
  microphone for two reads in a row (a device change stops input for a moment) unless it was clicked or typed into, and comes
  once per call: Cancel or Start recording, and closing a meeting's bar after a recording (which may have started before the
  call's app took the microphone), hold every call going on until its app lets go of the microphone. Nothing is offered
  while a meeting card or bar is shown, while Murmeli dictates, records a voice note or reads aloud. Turning the switch off
  takes an offered reminder away.
- The switch syncs like the other settings (D-80). Core Audio's output flag means an open stream, not audible sound: an app
  that keeps both streams open without a call (another dictation app, for example) would be offered; a hand check.
- Rejected: watching the camera (no API tells which app uses it, and many calls run without it), and a notification instead of
  the card (the owner's decision A).

## D-120: A note's lines as wide as the note, and a list you can drag wider (#229)
Changes D-110's two points on notes: lines of at most 470 pt, and a fixed 260 pt list. The owner asked for both in #229.

- The note's lines follow the note's width, 40 pt from its sides (`widthTracksTextView`): in a wide window a line gets long,
  as in Apple's Notes, which also wraps at the window's width. Headings, lists, quotes and code share the one text container.
- The list's edge is dragged (`NotesSplitHandle`, one AppKit view over the 1 pt line: the resize pointer, a drag, a
  double-click for 260 pt, and a VoiceOver splitter with increment and decrement of 20 pt). SwiftUI's resize pointer needs
  macOS 15, and `HSplitView` is what D-110 removed for giving the list more than half of a small window.
- `NotesListWidth` (MurmeliKit): 260 pt by default (460 pt since D-137), 200 to 480 pt, and the note keeps at least 320 pt, so in the smallest
  window the list is 200 to 275 pt. A narrower window shrinks the list without changing the stored width, which comes back when
  the window grows. The width is this Mac's (`AppSettings.notesListWidth`, never synced): it belongs to its screen.
- Rejected: an `NSSplitView` around the page (more code for one edge) and a reading width cap in a wide window (the owner
  asked for the whole width).

## D-121: Settings start under the page's title and grow to 900 pt (#232)
Changes D-111's column (at most 680 pt in the page's middle, at least 40 pt at its sides). In a wide window the column left a
band on both sides and its rows didn't line up with the page's title, unlike the app's other pages. The owner's decision on
#232: start under the title and grow with the window up to about 900 pt, extra space only on the right.

- `SettingsPage` pads the pane with the page margin (32 pt) on both sides, as History, the Dictionary and Statistics do, and
  caps the rows at `DesignScale.settingsWidth` (900 pt), placed at the left. The rows need no change: a control never gets
  wider than 260 pt and help wraps at 420 pt, so a wider row only moves the control to the right.
- The page still measures its own height (D-111). At the smallest window the rows get 16 pt wider than before.
- macOS 14's grouped form is left as it is (D-111: not looked at).
- About's block (icon, name, version) is centered over the rows, not the page: it heads them, as a section's title does.
- Rejected: the whole width with no cap (a switch 1,300 pt from its name in a very wide window).

## D-122: Meetings, a page of the main window (#240)
Extends D-54's sections, D-101's sidebar and D-109's one header for every page; D-82 and D-107 stay as they are. Recorded
meetings were listed among the notes, the bar said "saved in your notes" and its Open went to another app. The owner's
decisions on #240: meetings are listed only in Meetings, Notes leaves them out, and their files stay in the notes folder; the
page is a view of them.

- A note is a meeting when, after its first line, its first paragraph is a turn as the transcript writes it: `**name** (m:ss): `
  or `(h:mm:ss)` (`MeetingTranscript.isMeeting`, MurmeliKit). That is the same in every language, survives a renamed file and
  an edited heading, and recognizes every meeting recorded so far without a marker or a migration. It is read from the
  first kilobyte the list already reads (D-106), so nothing new is read. A typed note that starts with such a line counts as a
  meeting. Should a later part of #112 write a summary above the transcript, that part must keep the check working.
- One `NotesList` and its one editor serve both pages, which are never shown together: the page shown sets the list's kind,
  lets the shown note go (leaving asks first, as leaving Notes does) and filters the folder's notes. Every hook of the editor
  (a meeting being written, the folder move, closing, quitting, dictating into a note) stays wired once.
- The header has Record meeting… in place of New note: the menu's own toggle, so it does the same on every macOS (microphone
  only before 14.2), and Stop meeting while one records or saves.
- A meeting tells the note store each time it writes its file, so the page lists it at once and shows it growing (D-106's
  rule for a file changed elsewhere refreshes the note shown while you don't type in it).
- The bar's Open shows the meeting selected in the page, and its line says "Transcript saved in Meetings."
- The list is never narrower than its header needs, the name whole beside its button (`NotesListWidth.shown(…, narrowest:)`):
  "Besprechungen" needs about 283 pt, so in the smallest window the note gets 312 pt instead of 320 pt there. A whole name is
  worth the 8 pt; every other page and language stays within D-120's limits.
- Rejected: a folder of their own for meetings (D-82 and D-107 would change, with the move and the sync), and a marker
  written into new meetings (those recorded before would need a migration).

## D-123: A website rule's icon, loaded once from that website (#237)
Extends D-40 and D-85. A website rule's row showed the globe, while an app's row shows the app's icon. The owner's decision
on #237: Murmeli loads the site's icon from the website itself, without asking first, and says so in the help text and the
privacy statements. This is the first request that goes to a site other than Hugging Face and GitHub, so it is held narrow.

- Only the rule's own site is asked: its host or a subdomain of it (`www.`), over https, also after a redirect
  (`WebsiteIcon.allows`, MurmeliKit). Not the domain it belongs to: without the public suffix list, `user.github.io` would
  reach `github.io`. An icon kept on another website, such as a content network, is not loaded and the row keeps
  the globe: that site would learn which websites have rules. No icon service is ever asked, for the same reason.
- Never an IP address (also short and hexadecimal forms), `localhost` or a local name (`.local`, `.localhost`, `.home.arpa`,
  `.internal`, `.lan`), and never a name that resolves to a loopback, private, shared, link-local, unique local or multicast
  address (`WebsiteIcon.isPublic`), checked before each request and each redirect: asking the local network could make
  macOS ask for the Local Network permission, a prompt nobody asked for, and would reach devices at home or at work. The
  check is a lookup of its own; URLSession looks the name up again to connect, so a name whose answer changes in between
  (DNS rebinding), or a local network on public addresses, isn't caught. Good enough for an icon, and the texts say so.
- A session without cookies (none sent or kept), cache or stored passwords; every sign-in or client certificate request is
  refused; "Murmeli" as the only description of the client and "en" as its language, so the request is tied to no account
  and tells nothing of the Mac. 10 s per request and 20 s per site in all, a hard limit: the queue goes on at 20 s even
  while a name is still being looked up. The page is read up to 256 KB (its head is at the start), an icon up to 1 MB; the
  head's tags are found with a bounded pattern. A rule keeps its name without `www.`, so when that name doesn't answer, its
  `www.` name is asked.
- The page's head names the tab icon (`candidates`: `rel` icon by size, the smallest of at least 48 px first, then the home
  screen icon, then `/favicon.ico`; SVG is left out); at most three are tried. Only PNG, ICO, JPEG, GIF, BMP and WebP of up
  to 2,048 px are read, through ImageIO's thumbnail, never `NSImage(data:)` on a stranger's file, so a small file can't
  make Murmeli decode a huge or unexpected picture. It is kept as a 64 px PNG in `~/Library/Caches/<bundle ID>/Website
  icons`, on this Mac only, not in the synced Murmeli folder: an icon is not a setting, and each Mac loads its own.
- When: while rewriting is on and Settings → Rewriting is open, for a rule added, a rule from before and a rule from another
  Mac (#121), each site once per start, found or not (turning rewriting off empties the queue), one after another in a queue of the icons' own, so leaving the page or adding a rule doesn't cut a
  load off. A removed rule's icon is deleted at once, also when settings sync removes it while Settings is closed; an Undo
  loads it again.
- A dark mark on clear room gets a light rounded plate on a dark ground, a light mark a dark plate on a light ground
  (`WebsiteIcon.tone`); other icons are shown as they are.
- D-40 says the page's address is "never stored, logged or sent". That is about the page you dictate into and still holds:
  the icon request names only the rule's host, which you typed. The log says whether an icon was loaded, never for which
  site.
- Only the app's normal start sets the icons' folder and loader: `demo check`, `render-previews` and the test build have
  neither, so no check goes online and no real site's logo can reach a picture in the repository; `demo check` fails if a
  loader is set. `Murmeli website-icon <host> <file.png>` runs the loader once by hand.
- Rejected: an icon service (it would see the whole list of rules); following an icon to another website (the same, for
  each site that keeps its icon elsewhere); a switch to turn icons on (the owner chose no switch); a letter badge with no
  network at all (option C on #237); `/favicon.ico` first (one request fewer, but often only 16 or 32 px, soft at 48 px).

## D-124: A click on the pill stops a recording (#230) → D-136: the stop comes at the release, a drag moves the pill
Changes the pill's rule of 1.2 in `docs/design.md` and CLAUDE.md, which let every click through (`ignoresMouseEvents`). The
owner's decisions on #230: under the pointer the microphone turns into a stop square in the same pink (A), and a click stops
recordings only, never reading aloud (B).

- The panel stays borderless and `.nonactivatingPanel` and can never be key or main (`PillPanel`), so a click never activates
  Murmeli and the app you type in keeps its focus and its cursor. It takes the mouse only while the pointer is on the pill's
  capsule: `OverlayController` reads the pointer 30 times a second while the panel is on screen (in `.common` mode, setting
  `ignoresMouseEvents` only when it changes) and stops when the panel is put away. A global event monitor and a tracking area
  would do the same with more code: the panel ignores the mouse until the pointer is on it, so a tracking area alone never fires.
- The click is taken in the panel's `sendEvent`, as the meeting bar's panel does, not in SwiftUI: a borderless panel that is
  not key would otherwise spend the first click on becoming active. Every mouse event that reaches the panel ends there, so
  no click on the pill reaches the app below. A left click while listening calls `DictationController.stopFromPill()`, which
  ends whatever records through `finish()`, the shortcut's own path: a dictation, a push-to-talk hold (its later release finds
  no recording), a voice note, a translation, dictating into a note.
- After a stop the clicked pill keeps taking clicks for the double-click interval, and its panel isn't put away before then:
  a recording too short to transcribe hides the pill at once, and a double click's second click would land in the app below.
- While listening the pill is one VoiceOver button, "Stop dictation", the menu's existing words, whose press stops it.
- Rejected: stopping reading aloud by a click (the owner's B); a pointing hand cursor (a panel that isn't key gets no cursor
  rectangles, and the stop square says it); the stop square on every pill (only a listening pill can be stopped).
- Checked: `demo check` (`checkPillClick`) with the pointer put in by the check and real mouse events sent through the panel;
  `scripts/test-dictation.sh` clicks the pill where Accessibility shows it, from another app, and checks that the text field's
  app stays in front.

## D-125: A slider and a field in a table row of Murmeli's own (#231)
Changes D-108, which left sliders the system's own. The owner found the read aloud speed's slider and the Dictionary's new
row, a bare field in macOS's rectangular ring, ugly and old next to the new look, and chose option A on #231: a thin flat
track with the part up to the knob in the accent, a round white knob and a dot for each step.

- The slider is drawn in SwiftUI (`LookSlider`): SwiftUI on macOS has no slider style, and an `NSSlider` with a cell of our own
  would draw over AppKit's private layers. The pointer goes through an AppKit view (`acceptsFirstMouse`), so the first click in
  a window that isn't in front moves it too, as on macOS's slider; the arrow keys come from `onMoveCommand` after Tab, and
  VoiceOver gets macOS's `Slider` through `accessibilityRepresentation`. Which step a value, a click or a key gives is pure
  (`SliderSteps`, MurmeliKit, unit-tested), and a step's value is written on the step, so the speed reads back as 0.5.
- The knob is the switch's (`LookKnob`), with a 1 pt edge in the switch's off fill: white on white needs it to reach 3:1.
  The filled part takes the accent's text value, which reaches 3:1 on the page for every macOS accent and in every look.
- The field in a row stays the table's `NSTextField` with AppKit's field editor (Tab, Return, Esc and undo as before); an
  `NSView` behind it (`RowFieldGround`) draws the in-row field's ground and ring exactly while the field is editable, and the
  editor's own ground is turned off, which macOS turns on when editing starts.
- The Dictionary's columns: the first takes the room the others leave, each of them at its least, also after switching
  lists. `sizeToFit` widened every column in a wide window, and a narrower one then pushed the last ones out of view and pressed
  the first to its least, cutting "New replacement". "Write instead" is 140 pt at least and its placeholder is now "Empty
  removes it", so it is not cut at the main window's default size in any language.
- Checked: `demo check` clicks the slider's track (the nearest step, no ring), steps it with the arrow keys to both ends after
  Tab, and reads the field's ground in a new row, an edit in place and after Tab, gone after Return and Esc, the text where
  it was, and the placeholders whole at the main window's default size; `SharedControlsTests` refuses `Slider(` and
  `NSSlider(` outside the shared styles; `DesignColorTests` holds the knob's edge and the filled part to 3:1.
- Not checked by a test: VoiceOver on the slider (SwiftUI shows no accessibility elements inside its own process, and no
  release check shows the settings), and macOS 14's grouped form. Tried by hand.
- Rejected: a slider without step dots (option B on #231) and five named speeds as segments (option C); the typing speed's
  stepper, which keeps macOS's look (its own issue if wanted).

## D-126: Statistics: a marked bar without a box, a grid as wide as its card, tiles with a symbol (#227)
Changes D-102's outline on the bar pointed at and D-109's bare tiles. The owner found the box around a day's whole column
ugly, the activity grid odd in two thirds of its card, and the tiles unfinished; on #227 the owner chose the bar in a stronger
accent, a grid that fills its card up to 16 pt squares, and, from four looks drawn in the design system on 2026-12-17, the
tiles with an accent symbol (look B).

- The bars stay one drawing that never draws again while the pointer moves (#184): while a bar is marked the drawing is shown
  at 55 % (a property of its layer) and the marked bar is drawn once more over it in the full accent, from the same shape
  (`WordBarsDrawing.bar`), so the two can't drift apart.
- The grid's squares come from the card's inner width (`HeatmapView.size(for:columns:)`): the gap a quarter of a square and at
  least 2 pt, so the smallest window keeps today's 7.5 pt squares and all 53 weeks; past 16 pt squares the grid keeps that size,
  centered. One size feeds the squares, the outline, the pointer's square, the month names and the legend. The squares are
  one drawing with a VoiceOver element per day: as 371 views, every new width took 20.7 ms to lay out (P99), more than a
  frame while the window is resized; as one drawing 0.4 ms.
- The tiles: a 13 pt SF Symbol in the accent on a 26 pt light accent circle, hidden from VoiceOver, so each tile is still read
  as one element; the figure is 30 pt (`DesignScale.figure`), the hairline stays.
- Checked: `demo check` maps points inside every square and its gap at four widths, checks the grid's width against its card,
  each tile's symbol, the marked bar on every one of 300 moves within 16 ms P99, and 180 widths of the grid each laid out and
  drawn within 16 ms P99. Looked at in the previews: the tiles' labels in English and German at the smallest size.
- Rejected: drawing the bars again with the marked one (a redraw on every pointer move), and fixed larger squares (they don't
  fit the smallest window).

## D-127: The setup assistant on the page's ground (#239)
Changes D-51's look. The owner found the assistant still in the look from before the design system: a gray window under an
opaque title bar. A draft in the design system (Setup step), approved by the owner on 2026-12-17, is built.

- The window keeps its outer size and gets a clear title bar without a toolbar (`HostingWindowController(clearTitleBar:)`): the
  page's `surfaceContent` reaches the window's top and the window's buttons stand on it. The main window's option adds a toolbar
  to place its buttons in the sidebar, which the assistant has none of. 540 × 568 pt in all: the 540 pt below the title bar
  of #213 plus the bar's 28 pt the page now reaches under, so the longest step still fits in every language.
- A step starts 56 pt from the top, clear of the window's buttons; the button bar is 62 pt over a hairline. Both are named
  values of `SetupAssistantView`, off the spacing scale as `headerTop` is.
- The permission, model and folder rows are Settings rows between hairlines (`RowDivider`, `SettingsRowLabeledContent`). Allow…
  stays a normal button, unlike the draft: Continue is the screen's one main button (D-108), which `demo check` holds.
- The pill's stand-in desktop is one named value, `StageBackdrop`, the design system's setup backdrop, shared with the rendered
  previews instead of three copies of the same colors.
- `render-previews` draws each step from a real hidden window, so the pictures show the ground, the title bar and the buttons
  as the app does; "How to dictate" in English is the README's picture (D-36).
- Checked: `demo check` fails a step when the window has an opaque title bar or a toolbar, when the step starts under the title
  bar, or without the page's ground; the fit, the buttons and the one main button as before. Contrast on `surfaceContent` is
  `DesignColorTests`'.

## D-128: Murmeli's own menu for rows and the shortcut field (#228, part 1) → D-164: the reminder has no pop-up any more
Changes D-108 for these menus, D-115's "macOS's own context menu" and replaces D-118's colors. The owner found macOS's menus
out of place next to the design system's controls; a draft in the design system (Menu), approved on 2026-12-17, is built. The
work is split in three (2026-12-17): this part is the rows' menus, their … buttons and the shortcut field; the header and
settings … menus (#248) and the pop-up menus (#249) follow.

- What a menu shows, how the keys move, and where it opens are pure (`MenuModel`, MurmeliKit, unit-tested); `RowMenu` keeps
  building its groups from `RowAction`s and shows them in `LookMenu`.
- `LookMenu` is a borderless, non-activating panel that never becomes key, a child of the window it opens over, as the pill and
  the meeting bar are: Murmeli is never activated (D-98's stage, and the meeting bar over another app) and the window keeps its
  keyboard focus. Keys reach the menu through a local monitor while it is open; a click anywhere else closes it and goes no
  further, as on macOS's menus. The panel takes every mouse event and maps it with `MenuModel`, so what is drawn and what is
  clicked agree. It is placed in `WindowStage.visibleFrame(for:)`.
- A right-click follows the pointer until the button is up (one `nextEvent` loop), so press, drag and release runs an item, and
  a quick click leaves the menu open. The tables override `rightMouseDown` and get Control-clicks from `menu(for:)`, opening
  the menu once the click is over: a table that overrides `mouseDown` stops choosing its row on a click on newer macOS. The …
  buttons keep opening on a click.
- Delete and Remove are in the danger color again. D-118 had them plain because macOS 27 kept a red title on its accent color;
  here the marker is the light accent, and a text that would fall under 4.5:1 there (red or secondary on a bright personal
  accent in dark mode) is made only as much lighter or darker as it needs (`DesignColor.onMarkedMenuItem`), as `accentText` does.
- VoiceOver reads the panel as a menu with a menu item per item, each with its key, checkmark and whether it is off; as the
  keyboard stays in the window, opening the menu and each item the keys reach are also announced. VoiceOver's "show menu" on a
  table row asks `menu(for:)`, which opens this menu. Tried with VoiceOver by hand: not yet (see the pull request).
- A click in another app (a global mouse monitor, which needs no permission) or another app coming in front closes the menu, so
  one opened over a window of Murmeli that isn't in front never stays over the app you went to. On `demo check`'s stage the
  menu doesn't watch them: they would be the clicks of the person using the Mac during the run, which closed a check's menu
  once; the check calls the same step itself.
- Checked: `MenuModelTests`; `DesignColorTests` for the menu's text on the marker in every look and accent; `demo check` opens
  real menus by posted events on the unseen stage (placement, keys, clicks, press, drag and release, edges, a long menu,
  VoiceOver's elements, another app coming in front through the real observer, no key window). A sabotage of Esc, the click outside, the release, VoiceOver's role and the placement each failed it.
- Rejected: an `NSMenu` with custom item views (its highlight and tracking stay macOS's, the point of D-118), and a key panel
  (it would activate Murmeli and take the keyboard from the window).
- Part 2 (#248): the History's …, Add language, Add app and the two models' … open this menu too. `RowMoreButton` takes a
  title for a button with words, whose menu opens with left edges together, and a `hook` name under which `demo check`
  reads the menu as it is drawn now and finds the button to click; `lookMenu()`, which styled SwiftUI's `Menu` over macOS's menu, is gone.
  The speech model's … reads the disk once when it opens (#59), so files deleted meanwhile turn Show in Finder off (#83).
- Part 3 (#249): a pop-up menu (`LookPopUp`) opens this menu too. The transparent `NSPopUpButton` stays, for the keyboard
  focus and for VoiceOver's pop-up button with its value; what would open macOS's menu (a click, Space, the up and down
  arrows, VoiceOver's press and show-menu) opens Murmeli's under it instead, left edges together, at least as wide, with
  the chosen one checked and marked; a press, drag and release chooses, as the row menus' right-click does, and a release
  where it was pressed keeps the chosen one marked. A letter on the closed pop-up chooses the next choice with it without
  opening the menu, as macOS's did; Return stays the window's. The menu takes the keys through the app's local monitor, so a
  panel that isn't key (the meeting reminder offered for a call, which leaves the keys with the call's app) is made key
  while its menu opens, without activating Murmeli; never on `demo check`'s stage (D-98), where the check reads that it would.
  A menu whose anchor lies outside the visible area (VoiceOver pressing a pop-up scrolled out of view) stays whole on the
  screen, and a menu wider than its lines marks the whole width. Checked: `demo check` on the controls page by posted events
  (click, press, drag and release, a click on a choice in the menu's panel, a second click through the menu's own monitor,
  Space, Down and Return, Up, Esc, letters, VoiceOver's press on the cell and the button, off), every pop-up of every settings
  page (choices, check, placement, off), and the meeting reminder's Record over its panel chosen with C and Return. Rejected: an `NSMenu` with custom views (D-118's reasons) and a SwiftUI picker (no
  menu of our own).

## D-129: The presence check waits for the Dock's animations and names its sub-steps (#245)
Local CI merge once failed with "Murmeli became the active app" in `checkPresence` (Italian, about 228 s into the run), the
one check that minimizes a real window and shows it again through `show(activating: false)`.
- Tried to reproduce on 2026-12-18 on the stage under `.prohibited`: the minimize and show-again sequence 200 times, the
  whole presence check 160 times, and the sequence with the minimize's pause cut from 0.6 s to 0.2 s and 0.05 s, 100 times
  each: 0 activations in 560 rounds. The cause stays unproven; a click on the minimized window's tile in the Dock during
  the run, or a minimize still running under Local CI's load when the restore started, are the candidates left.
- Changed: the minimize and the restore are waited for to their end (`didMiniaturize`, `didDeminiaturize`, at most 5 s
  each) instead of fixed pauses, so the restore never starts during the minimize and the window lies in the Dock only as
  long as needed; and each move names its sub-step in `Unseen.step` ("checkPresence: minimize", "show minimized",
  "close", "reopen", "menus"), so a recurrence names the call that made Murmeli active. A posted activation during
  "show minimized" failed the run naming that sub-step.
- Kept: the guard as strict as before (every activation fails the run), the real minimize and restore (no stand-in), and
  D-98's choices.
- Amended by D-132 (#260): the restore moved to a release check, since the Dock's restore itself was the trigger.

## D-130: A time limit on `say` in the test scripts (#254)
On 2026-12-18 Local CI release stopped after "screen other window (EN)" of `scripts/test-transcription.sh`: the next
step used no CPU for 10 minutes until the load gate's watchdog stopped the run, naming only the check.sh step. coreaudiod
held five audio contexts from the step's start until the stop, which points at `say -v Anna -o swiss.aiff`; the same
command by hand right after took 1 s and the rerun passed. Why the speech service hung stays unproven.
- Decided: `scripts/voices.sh`, which every test script that speaks a clip sources, defines a shell function named `say`.
  It runs the command in the background with a 30 s limit; on the limit it stops it (TERM, then KILL), removes the part of
  its `-o` file, prints one note naming the script, line and voice, and tries once more. A second hang fails with 124 and
  a line naming the call (or the voice list). A call that ends by itself keeps its output and exit status; a failure
  that is not a hang is not retried. Every command in it is guarded against test-session.sh's `set -E` and ERR trap.
- Why 30 s: measured on the owner's Mac while idle, one sentence took at most 1.12 s (median 0.54 s, 30 runs), the
  two-minute clip of the transcription test 1.4 s and the voice list 0.34 s; 30 s is over 20 times the slowest, so a busy
  Local CI does not trip it, and a hang costs about a minute instead of ten.
- Why a function with the command's name: it covers the 23 calls in 11 scripts and any later one without editing them; a
  `speak` helper would miss a plain `say` added later.
- Checked: `scripts/test-voices.sh` in Local CI quick, with a stand-in `say` and a 2 s limit (a normal call, one hang, two
  hangs, a failure, the ERR trap, the voice list).

## D-131: The release checks run with the installed Murmeli quit (#258)
On 2026-12-18 two release checks failed at "owner's data" although every other step passed: the owner's running
Murmeli deleted two dictations that had just passed its one-week retention (its prune timer runs every 5 minutes), so
the history's checksum changed during the run. Settings from another Mac, a voice note or a meeting, and a dictation
of the owner's would trip the same comparison.
- Decided (the owner, option B): `scripts/owner-app.sh` tells whether an app with the bundle identifier
  `io.github.nolvane.murmeli` runs (`lsappinfo find`, an exact match). The shared harness `scripts/test-session.sh`
  fails at "preconditions" while it runs, before it builds a helper, takes a key or reads the owner's data, and
  `scripts/check.sh --stage release` stops before its quick stage. A development build (`build/Murmeli.app`) counts,
  since it writes the same data; the test build, "Murmeli Test Keys" and "Murmeli Update Test" have identifiers of
  their own and never count. The identifier is fixed in the file, never read from the environment, so a leftover
  variable cannot turn the check off. This amends D-43: the owner's data is compared as before, with the installed
  Murmeli quit.
- When the owner's data differs and the installed Murmeli runs at that point, the failure says it was started during
  the run (`owner_data_problem`), at the check's own step and in the cleanup.
- Weighed: A, comparing only history entries younger than the retention, would parse the owner's dictated history and
  still fail falsely on sync, notes and dictations; C, quitting and reopening Murmeli automatically, could cut off a
  meeting or a dictation.
- Checked: `scripts/test-owner-app.sh` in Local CI quick, with stand-in apps whose executable is a shell script that
  sleeps (made-up identifiers per run: the owner's, `.test`, `.test.keys`, `.updatetest`), the owner's data verdict, and
  the ERR trap. The stand-in test waits for each stand-in's process, since LaunchServices lists a launch before its
  process runs.

## D-132: The restore of a minimized window from the Dock is a release check, not an unseen UI check (#260)
After D-129, the unseen UI checks still failed now and then with "Murmeli became the active app", now named at
"checkPresence: show minimized": once in Local CI release on 2026-12-19 (French), and in 2 of 88 runs of the full UI
check run 4 to 6 at a time with a build of main (it, es, about 250 s in).
- Measured on 2026-12-19 with temporary tracing (not committed): `deminiaturize(nil)` runs the Dock's whole restore
  (about 0.56 s) inside the call, `orderFrontRegardless()` comes only after it, and the window never becomes key or
  main. So neither a second restore path nor a key window activates the app; the Dock's restore is the trigger. Why it
  activates only now and then, and only in the full run (640 rounds of the sequence on its own, with and without
  Settings open, had none), stays unproven; something earlier in the run may be a precondition.
- Decided (option B of the triage): `checkPresence` keeps the real minimize and the Dock icon kept while minimized, then
  closes the minimized window, which plays no animation, and checks it is neither minimized nor visible.
  `Murmeli demo restore-check` (`DemoCheckRestore.swift`) shows a minimized window again through the Dock's real
  restore, twice on the stage with `show(activating: false)` and twice on the display with `show(activating: true)`, the
  running app's path. It runs in Local CI release after the end-to-end dictation test, where the keyboard may be taken.
  An activation there is printed as a note, not a failure. This amends D-129's "kept: the real minimize and restore":
  the restore is now tested in release only, not in every merge.
- Kept: the unseen guard (D-98) exactly as strict, every activation failing the run with its sub-step named; the app's
  restore code (`HostingWindowController.show`, `SettingsWindowController.show`) unchanged.
- Weighed: A, a stand-in restore while a stage is set, would no longer prove a real restore anywhere; C, keeping the
  restore in the unseen checks, keeps a flaky check.
- Checked: the changed unseen check ran 96 times, 6 at a time with the same script, with no activation. A posted activation in
  "checkPresence: minimize" fails the run, naming that sub-step. The restore check fails when showing a minimized
  window leaves it minimized.

## D-133: A meeting's microphone takes its first channel, and an empty meeting says why (#262)
Amends D-82. A meeting on test build 1.1.0 (143) ended with "Nothing was said." although the owner spoke.
- Measured on 2026-12-20 on the owner's Mac: with echo cancellation on, which only meetings use (D-82), macOS hands the
  microphone over as 4 channels (`kAudioChannelLayoutTag_DiscreteInOrder`, without it 2). `AVAudioConverter` with
  `downmix` turns more than 2 channels into exact zeros: the 4 channels carried the room at about -50 dBFS, the mono
  result was all zeros. A synthetic buffer of 3, 4 or 5 channels does the same; 1 and 2 convert fine. So every meeting
  recorded "Me" as silence since D-82, every piece fell under the silence gate, and nothing threw or was logged.
- Decided: the conversion to mono takes the first channel (`channelMap = [0]`) when the input has more than 2 channels
  (`MonoInput` in MurmeliKit); 1 and 2 channels keep the mix-down, so dictation from them records as before, and a
  dictation from an input with more channels (an audio interface) now gets its first channel instead of silence. The 4 channels of
  echo cancellation are equal sample for sample (measured), so the first one is the processed voice the mix-down should
  have given. `MonoInput` brings AVFoundation into MurmeliKit, which otherwise holds plain logic, because the converter
  setup is what has to be unit-tested and MurmeliKit has the only test target.
- The silence gate looks for speech, not the piece's average (`MeetingSilence`): 0.1 s windows; a piece counts when its
  third loudest window is above -54 dBFS and at least 8 dB above its quiet windows (the window at the 20th percentile), or when
  even its quiet windows reach -40 dBFS. A piece under half a second (a short turn after speaker separation) has too
  few windows to compare and counts when its loudest window is above -54 dBFS. The average of a 30 s piece hid quiet or sparse speech, and with echo
  cancellation a quiet room measured -51 dBFS in its quiet windows here, above the old gate. Room sounds (a knock, a
  chair) may now reach the model; that costs a little time and loses no speech. The app's sound (the process tap, no
  room in it) also counts when its whole piece is above -54 dBFS, as before, so a voice over music in a call is kept.
- A microphone that sends only exact silence is noticed: a notice after 30 s (as the app's, D-82), and an empty meeting
  ends with its reason: the microphone sent no sound, sound came but no words were made out, or nothing was said.
- When a meeting ends, one `notice` line (kept in the Mac's log) holds counts only: seconds per source, pieces, pieces
  without speech, empty and failed, the microphone's channels and whether echo cancellation was on. Never text or a
  file name.
- `Murmeli meeting-microphone <seconds> [--no-echo]` records the microphone as a meeting does, in memory only, and prints
  its channels, level and whether it holds speech; `scripts/test-meeting.sh` (Local CI release) runs it, so the real
  meeting microphone is checked for sound from now on.
- Weighed: turning echo cancellation off for meetings: the others' voices from the speakers would come back as "Me"
  (D-82's reason), and any input with more than 2 channels would still convert to silence.
- Checked: `MonoInputTests` fail for 3 to 5 channels with the mix-down; `MeetingSilenceTests` fail with the old average
  gate; `meeting-microphone` on this Mac gives -48 dBFS with 4 channels (all zeros before).

## D-134: Meetings are marked beta (#267) → D-164: also the speaker switch in Settings
The owner asked in chat on 2026-12-20 to mark the meetings feature as beta. Extends D-49's list of what shows the Beta tag.
- Marked where meetings begin: macOS's own menu item badge "Beta" on Record meeting… and Stop meeting (the title stays,
  so the item's name for VoiceOver and the menu check don't change), the Beta tag at the end of the sidebar's Meetings
  row, in the reminder card's headline row (read with the headline by VoiceOver), and after "Offer to record when a call
  starts" in Settings → General, as the other beta settings. README, CHANGELOG and `docs/design.md` say beta.
- Not marked: the Meetings page's header (in German the tag would take the note 53 pt of the smallest window), the
  recording bar and its notices (the reminder before every start carries it), and the settings search, which shows no
  tag for any beta setting.
- `BetaTag` moved to `UI/Style` (D-108) with a look for the meeting cards' glass in system colors (design 6.2) and the
  scale's 4 pt sides instead of 8, so German "Besprechungen" and its tag fit the sidebar.
- Only the mark: nothing in how meetings work changes, and the call offer stays on by default. Removing the mark later
  goes the way D-49 removed one.
- Checked: `demo check` fails when a menu item other than the meeting's has a badge, when a sidebar row other than
  Meetings has the tag or its name does not fit beside it (five languages, chosen and not), when the reminder has no tag,
  or when a settings page shows a tag other than its three; a unit test holds the tag's contrast on the chosen row with
  every accent.

## D-135: A meeting stops by itself when its call ends, and asks when that isn't sure (#264)
The owner asked for it in chat on 2026-12-20 ("normally it always stops automatically; when it is not sure, at least
ask") and took the triage's recommendations: an unanswered question stops after 2 minutes (A), a meeting with only the
microphone asks after 5 minutes of silence (B), and a switch "Stop recording when the call ends" in Settings → General,
on by default and synced (B). Amends D-82 (the app quitting now stops the meeting instead of keeping the microphone,
with the switch on) and D-119 (the call watch also reads while a meeting records an app, whatever the offer switch says).
- `MeetingEnd` (MurmeliKit, pure) decides on every tick. Armed only once the recorded app had the microphone in this
  meeting, so a meeting started before the call, or with an app that never takes the microphone, never stops by itself.
- A stop without asking needs the app to let go of the microphone and close its sound output for 15 s (longer than the
  watch's allowance for a device change), or to quit. This also holds while paused. The plan's first rule (the
  microphone gone and the tapped sound quiet) was dropped after the plan check: a muted call app that drops the
  microphone, in a quiet stretch or without the system audio permission, would have stopped a running call.
- It asks when the app let go of the microphone but keeps its sound open (muted, a lobby, an app that keeps it open after
  the call), and when nothing was said for 5 minutes (no speech in my pieces, no sound from the app). Keep recording
  holds a "call seems over" question until the app takes the microphone again, and a "quiet" one until sound returns.
  An unanswered question stops after 2 minutes; the app then leaving the call stops at once. The 2 minutes run only
  while silence means something: not while paused, not while the others are heard (a muted listener in a running call
  is never stopped for not answering), and in an app meeting only once the app's sound was ever heard (without the
  system audio permission the tap gives only silence). While paused, only the app leaving the call stops it; the
  "call seems over" question waits for Resume. VoiceOver announces the question.
- A failed Core Audio read (an empty process list, as while Core Audio restarts) counts as not known, never as the end,
  and the countdowns to a stop or a question start again.
- The watch is set while the meeting records or is paused and cleared at Stop; clearing it keeps the offer's state, so
  the call still running after its meeting stopped is not offered again.
- With the switch off nothing of this runs, and the app quitting keeps the microphone as before.
- AC11 ("before macOS 14.2 nothing changes") and Decision B differ: there every meeting has only the microphone, so it
  asks after 5 quiet minutes and, unanswered, stops 2 minutes later. The owner's decision wins; the switch turns it off.
- Checked: `MeetingEndTests` (22 cases), `demo check`'s meeting section with stand-in reads and clock (the call ends, a
  short drop, never armed, a failed read, the question with Stop and Keep recording, unanswered, paused, the app
  quitting, the switch off, a quiet meeting without an app, the question's panel without the keys) and its call section
  (the watch's hand-over, the offer state after a meeting, the offer switch off). Real call apps' behaviour on mute and
  call end is not checked by a test; see the pull request's "What to try".

## D-136: The pill has four places, chosen by a drag or in Settings (#263)
The owner asked in chat on 2026-12-20 for the pill to be movable to fixed places on the screen, snapping there rather
than placed freely. Their decisions on #263: the four edge centres (A); at the top the live text goes below the pill and
Settings says "next to the pill" (A); each Mac keeps its own place, not synced (A); a drag plus a "Pill position" pop-up in
Settings → General, so it can be found and used with the keyboard and VoiceOver (B). Amends D-124.
- `PillPlace` (MurmeliKit, pure): the nearest edge centre to a point, and the panel's place 8 pt inside the visible area's
  edge. The visible area already leaves out the menu bar, the notch and a Dock at any side.
- The drag lives in `PillPanel.sendEvent`: the panel moves itself, not by AppKit's window drag (`performDrag`,
  `isMovableByWindowBackground`), which could make Murmeli active (D-124: never key, never active). A move under 4 pt is a
  click. The stop moved from the press to the release, as a macOS button acts, so a press that turns into a drag never
  stops a recording. Only a press on a showing pill's shape holds it. While held, the pointer poll leaves the panel taking
  the mouse, and a hide waits for the release; a release that never reaches the panel (a system gesture, a lock) ends the
  hold once the poll sees the button up, and ordering the panel out ends it too, so the pill can't stay stuck.
- The release snaps to the nearest place on the display under the pointer, else the nearest display. The panel moves
  there in a quarter second, in steps on the main run loop (AppKit's window animation didn't run for a panel of an app
  that isn't active, and its blocking form would hold the main thread, D-31); at once with Reduce Motion.
- At the top the pill goes below the meeting bar where it would cover it (a message during a meeting). A meeting bar
  that appears while a pill already shows doesn't move it.
- At the left and right an invisible copy of the live text below the pill keeps the pill at the edge's centre while the
  text comes and grows (replaced by D-140: the pill stands upright there, its text beside it). The pill slides to its new edge inside the panel while the panel moves; a place chosen in
  Settings while the pill shows moves it there.
- Rejected: free placement (the owner asked for fixed places), corners (B in question 1), syncing the place (screens
  differ between Macs).
- Checked: `PillPlaceTests`; `demo check`'s pill section drags the pill to each place on the stage (each chosen and
  stored, the panel at its place), never stopping the recording, a small move still stopping it, clicks beside it going
  through after the release, a held pill not hiding, the top place below a meeting bar, the panel never key; previews of
  the top, left and right places. A real drag from another app is not in `scripts/test-dictation.sh`.

## D-137: The main window opens at 1200 × 760 pt, the notes list at 460 pt (#276)
The owner found the main window too small by default (2026-12-20, test build 1.1.0 (148)): meeting titles in the list were
cut and the note had little room.
- The window's default content size is 1200 × 760 pt instead of 860 × 640 pt. It fits a 13-inch MacBook Air's visible
  area; `HostingWindowController.fit` (D-50) still shrinks it on a smaller screen. A size you drag stays while Murmeli runs,
  as before; it is not stored across restarts (as before, the recommendation the owner followed).
- The notes list's default is 460 pt instead of 260 pt (amends D-120): a meeting title from FaceTime with its date fits in
  all five languages (measured at the row's 14 pt medium font: 339 to 385 pt of text, plus 62 pt of row margins). A longer
  app name may still end in "…". A width you dragged stays; a double-click puts 460 pt back. At the default window the
  note gets 522 pt instead of 382 pt.
- The standalone settings window (demo and previews only) keeps 860 pt, so its checks for cut text stay as strict.
- Checked: `NotesListWidthTests`; `demo check` (the window's default size, the German FaceTime meeting title whole in the
  list, the existing drag, limits and double-click checks with the new default).

## D-138: Meetings are written without Markdown signs (#272)
The owner saw a meeting's transcript show "#" before its title and "**" around each speaker's name, unlike a note
(2026-12-20, test build 1.1.0 (148)), and asked for it to be consistent with notes, the choice handed to the agent.
- `MeetingTranscript.markdown` writes the title as a plain first line and each turn as `name (m:ss): text`. The editor
  already shows a first line as the title without a sign (#199); D-106's rule (signs kept and dimmed) is unchanged.
- On the Meetings page only, a paragraph that starts with a turn shows the name in bold (`MeetingTranscript.turnNameLength`,
  also above the inline-style limit for a long turn); a note on the Notes page never gets this style.
- Detection (amends D-122): a note is a meeting when the first paragraph after its title is a turn in the new form or in
  the old `**name** (m:ss): ` form, so every meeting recorded before stays on the Meetings page with no migration. Older
  files are not rewritten and keep their dimmed signs (the recommendation the owner's hand-over covers; → replaced by D-155:
  shown without them).
- Rejected: hiding the signs in the editor (in meetings only, or in every note), which would change D-106 or make one
  editor show two rules.
- Accepted risk: a typed note whose first paragraph after the title starts exactly like a turn ("Call (9:30): agenda")
  is now listed under Meetings; before, the bold signs made that impossible.
- Checked: `MeetingTranscriptTests` and `MeetingSpeakersTests` (new format, both formats detected, false cases, a name
  with parentheses, a long turn), `demo check` (the meeting shows no signs and a bold name; a turn-like line on Notes stays
  plain; an older meeting still listed; the session writes and renames speakers in the new form).

## D-139: A meeting's note grows at the first pause after 15 s and is read-only while it records (#275)
The owner asked to see the transcript live in the meeting's note (2026-12-20, test build 1.1.0 (148)) and chose the
recommended options: shorter pieces, so text appears soon after each pause, and the note read-only until Stop.
- Amends D-82: a meeting's piece ends at the first pause once it is 15 s long (`PieceCutter` `earliestSeconds`), at most
  30 s as before when nobody pauses. A pause is 0.3 s under a quarter of the piece's speech so far and under silence
  (-54 dBFS, MeetingSilence's gate), so a noisy microphone still cuts between sentences, never inside a word. Only new
  samples are searched on each 0.5 s tick. File transcription (D-78) and speaker separation keep their cutters.
- Measured with the meeting test (`measure.py --meeting-cutter`, the five synthetic meetings of D-81, word error rate,
  30 s → first pause after N s): 8 s made German, French and Italian worse (3.95 → 4.42 %, 8.93 → 9.09 %,
  4.08 → 4.33 %), 12 s French (8.93 → 11.8 %), 20 s German (3.95 → 4.27 %). 15 s was better in all five: English
  5.75 → 5.60 %, German 3.95 → 3.55 %, French 8.93 → 8.21 %, Italian 4.08 → 3.50 %, Spanish 4.43 → 4.02 %. So 15 s,
  not the 8 s first planned: text appears about 15 to 30 s after it was said instead of up to 30 s plus the wait.
- The open note follows: when the new text only adds to the old, just the tail is appended and styled, so a two-hour
  transcript updates within D-31's 50 ms; the view follows the end while it is in view and stays where you scrolled to
  otherwise.
- Amends D-106 for one note: a meeting's note is read-only while it records, with "Recording. You can edit the
  transcript after the meeting." above it, so the next write never overwrites what you typed; Dictate into this note is
  off meanwhile (dictation was already refused during a meeting). It becomes editable after Stop, also when Stop
  writes nothing new (`NoteDetailModel.isRecording`, updated when the meeting's state changes).
- Checked: `EarlyCutTests`, the meeting test above, `demo check` (the live note: read-only with its line, follows a
  two-hour transcript's new end in under 50 ms, stays when scrolled up, editable after Stop; the quiet-speech meeting now
  carries its words' own time).

## D-140: At the left and right the pill stands upright, its text beside it (#273)
The owner tried test build 1.1.0 (148) on 2026-12-20: dragged to the left or right edge the pill stayed horizontal, and
they expected it to turn upright there. Their decision on #273: the text goes beside the upright pill. Amends D-136.
- At `.left` and `.right` the pill is 44 pt wide: the status light at the top, the wave below it, drawn by the same
  `Waveform` turned a quarter (one wave for every place, so its motion and colours stay the same). One `AnyLayout` changes
  between a row and a column, so the pill keeps its identity and its glass morphs when it moves between a side and the
  top or bottom.
- The live text sits beside the pill, towards the screen's middle (right of it at the left edge, left of it at the
  right), in a bubble as wide as its text up to 560 pt (the shared `CappedWidth`), so it stays next to the pill. The
  invisible copy of D-136 is gone: in a row the pill stays at the edge's centre by itself.
- A message (reading aloud, a refusal) can't fit an upright pill: the pill keeps its symbol and the text shows in the
  bubble beside it. A voice note shows its symbol and the wave without the word "Note" (the symbol already says it).
- The click shape (D-124) is the capsule whichever way it stands: the radius is half the shorter side. The panel is
  640 × 240 pt (was 180 pt high) so the upright pill and its rewriting glow fit.
- Checked: `demo check` (each place's pill is upright at the sides and lying at the top and bottom, the upright pill takes
  a click on itself and none beside its rounded end, a message at the side leaves the pill 44 pt wide),
  `render-previews` (`overlay-<state>-<place>.png` for listening, rewriting, a note, done and a message).
- Rejected: the text above or below the upright pill (it would leave the edge's centre and cover more of the window
  beside it), a separate vertical wave view (two waves to keep alike).

## D-141: The clean-up and the rewrite check lean towards what was said (#278, #279)
A review of the whole app ran everyday sentences through the clean-up: it deleted clauses, units and real words. Deleting
a meant word is worse than leaving a filler, so every rule that could do it got narrower. Amends D-66, D-63, D-64, D-30.
- Corrections: a stretch with a negation is deleted only when the repair is negated too ("keinen Kaffee, nein, keinen Tee"); after an apology or "wait" ("sorry", "pardon", "warte" …) what
  follows must be at most three words or put one number in the place of another; a verb where a corrected word would stand
  ("den Schlüssel, nein, den habe ich") means a new clause, which stays.
- Fillers: outside English "um" is one only at a sentence start ("Wir ziehen um, weil …" keeps it). "mm", "hm" and "heu"
  only between pauses, never after a number; "M." is a letter or a title, "M," a hum.
- Repeated words: "ihr", "zu", "it", "ton" and "son" are doubled in real sentences, so only three in a row are a stutter.
- Spoken signs: "colon" next to a body part, Spanish "coma" before "por favor" and Italian "secondo me" are words.
- The rewrite check keeps the decimal mark ("2,5" is "2.5", never "25"; three digits after a mark are thousands) and sends
  a result back that says fewer negations than the dictation, or, translated, none at all (`negationLost`). A false alarm
  only costs the rewrite. An edit and a reply are left out: they may change the meaning on purpose.
- Swiss spelling leaves four groups of at most 255 alone, an IP address.
- Checked: `DisfluenciesTests`, `FormattingCommandsTests`, `RewriteTests`, `SpokenLanguagesTests`; the tuning and held-out
  sets score as before (106 and 104 of 110), without a new baseline.
- Known gaps: "Ich nehme das Auto, sorry, das Velo brennt" (three words with a verb the list doesn't know) is still cut.

## D-142: Sync never touches the history, a copied installation gets its own ID, an unreadable dictionary stays in use (#280)
The review of the whole app found three ways to lose stored data. Amends D-80, extends D-25 and D-41.
- How long dictations are kept no longer syncs: a Mac that joined a folder took over the other's shorter time and deleted its
  older dictations at once, without a question. A value a test build left in a settings file is unknown now and ignored.
- The random sync ID counts only while the settings macOS keeps per Mac (`ByHost`) hold it too. Settings copied to a new Mac
  come without them, so that Mac makes its own ID, goes on with the saved state and leaves the first Mac's file alone;
  before, both wrote one file and never synced. Every Mac takes a new ID once with this version; its old file stays, harmless.
  Rejected: a hash of the Mac's hardware ID, which would be a new identifier to store and explain.
- A dictionary file that is there but can't be read keeps the words loaded last, is tried again at every dictation, turns
  editing off and is named above the table. Marks of words from corrections go only when the file in use was really read.
- `demo check --only <steps>` runs single steps while trying a change; Local CI runs all of them.
- Checked: `demo check` (sync with different times, an older file with the setting, a copied installation, an unreadable file).

## D-143: A meeting that loses a side, its microphone or its file goes on or asks (#281)
Amends D-82 and D-135.
- Every five seconds both sources are looked at: one that should record but can't is started again, the microphone through the
  choice a dictation makes (D-26: the chosen one, else the default input). A notice says which side is missing until it is
  back. Meanwhile its silence neither asks "Stop recording?" nor stops the meeting; the call's end and the app quitting do.
- Resume without a microphone stays paused, says why and can be pressed again; before, it ended the meeting.
- A transcript that couldn't be written after Stop exists only in memory: Record meeting…, Close and Quit ask first (Save
  again, Cancel, Don't keep), and the bar has "Save again", which writes the meeting's file or a new one, never over another.
- Quitting waits for the last pieces or 15 s, whichever comes first, and not for telling the speakers apart; before, a piece
  that never finished held it for good. The question above may take longer.
- The transcript's title has the time the meeting started at every write: the time of the write changed the first line, and
  the live note lost its place. A failed write is logged with its error's kind, never its text, which can hold a file's name.
- Checked: `demo check` (`DemoCheckMeetingRecovery.swift`) with stand-in sources that go and come back.

## D-144: One clock for both sides of a meeting, a voice is no pause, a restart that waits (#282)
- A piece's time was what its source had delivered, so a source that started late or restarted was too early from then on. Each
  half second its position is compared with the meeting's clock (`MeetingTiming`): half a second behind at a cut or with nothing
  waiting, or two seconds at once, it is moved on. The clock stands still while the Mac sleeps, else a night would become hours
  of silence in memory. The sound kept for telling speakers apart gets silence of that length.
- The early cut of D-139 compared a moment with the whole piece so far, so a quiet voice after a loud one was cut mid-word. Now
  a quiet moment also has to be a quarter as loud as the second before and after it, or as steady as only a room's noise is
  (its loudest 50 ms at most 3 dB above its quietest). Silence under -54 dBFS still cuts at once.
- "Restart now" opened Murmeli after one second, while a meeting was still being saved, so it stayed closed. The helper now
  starts when Murmeli really quits and waits for its process to end; a cancelled quit forgets it.
- Checked: unit tests of the cut and the clock, `demo check` with sources that start late, `scripts/meeting-test/`.

## D-145: Settings show and keep what is true (#286)
- A shortcut field that waits for keys stops when you go to another app or its window closes: the shortcuts are off meanwhile
  and the field hears nothing there. One place, `HotkeyManager`, since only one field records at a time (extends D-113, #224).
- The chosen microphone's name is kept on this Mac next to its ID, so the menu names it while it isn't connected ("… (not
  connected)"). Neither syncs (D-80) nor is logged (D-26); dictation uses the system default meanwhile, as before.
- "Open at login" changes the login item only by a click. Before, showing that a try had failed was taken for a second try,
  which took Murmeli out of the login items and the message away.
- A window in full screen is not fitted to the screen's visible part, the one exception to D-50.
- Checked: `demo check` (`DemoCheckSettingValues.swift`, `DemoCheckShortcuts.swift`); real full screen is tried by hand.

## D-146: No release of a published version, none with the wrong update key (#288)
- `make-release.sh` stops before it builds when `v<version>` is a tag on this Mac or on `origin`, and when `origin` can't be
  asked: a second disk image and appcast named like a published version could reach installed copies by mistake. So the next
  version is set in `Resources/Info.plist` before the first notarized test build after a release. `--test` still builds a
  published version: it isn't notarized and writes no appcast. Rejected: a notarized test build without an appcast, a third
  kind of build to keep apart.
- It stops before anything goes to Apple when the keychain has no update key or another one than the app was built with (D-16):
  Sparkle's tool only prints a warning. Only public keys are read (`generate_keys -p`).
- VBx, compiled in with speaker separation (D-83), is credited in `THIRD_PARTY_NOTICES.md`.
- Checked: `scripts/test-release-guards.sh`, in Local CI's quick stage; it fails when either stop is taken out.

## D-147: One German spelling and one word for each thing (#287)
- A space before "…" ("Exportieren …"), „…“ for quotes, "Tastenkürzel" (short "Kürzel"), "Besprechung", and requests with -e
  ("Drücke", "Versuche"): each the form most texts already had. "Sprachmodell" is the speech model only; the model that
  rewrites is the "Umschreibmodell".
- `scripts/check-translations.swift` (D-8) fails on the retired forms and names the text.

## D-148: A note's file keeps what belongs to it, and only Murmeli's notes move (#285)
Amends D-107, extends D-106 and D-122.
- Notes and meetings are saved through `NoteFile.replace`: the new text is written next to the file and the two are exchanged,
  which keeps Finder tags, other attributes, permissions and the creation date (D-114). Before, every save was a new file and
  dropped the tags for good. A disk that can't exchange files gets the old way, since the text matters most.
- A title that changes only its upper and lower case renames the file without " 2": the taken name is the note's own file.
- A note in iCloud Drive that isn't on this Mac is asked for and not waited for. The list shows it by its file name and says so, a
  search finds it by title, the editor says it isn't downloaded, and the folder is read again every four seconds while the
  notes are on screen. Such a meeting is under Notes until its text is there (D-122 tells meetings by their text).
- Leaving a note can rename its file; the selection and Delete go on with the new name.
- Moving the Murmeli folder takes only files the notes list shows (`VoiceNote.isListed`), no longer every Markdown file; the
  question says that others stay.
- Checked: unit tests, `demo check` with stand-ins for files not downloaded; real iCloud Drive on two Macs is tried by hand.

## D-149: A press while the last dictation is written, another input, and the word boost again (#283)
Amends D-37 (a lost microphone ended the dictation), D-38 (a paste without an outcome) and D-26 (when the input is chosen).
- Push-to-talk pressed while Murmeli still writes the last dictation waits: still held when that is done, recording starts then.
  Released earlier, or with any other shortcut, the pill says "Still writing the last dictation" and shows the work again.
  Recording a second dictation at the same time would need two flows and two places in the text; the wait is short.
  Murmeli's own ⌘V is not counted as a key you typed, since it would end the waiting hold.
- When the input changes (headphones connect, a microphone is unplugged), recording goes on with the chosen microphone if it can
  record, else with the default one, and keeps what was said (`AudioRecorder.goOn`, also used by a meeting's microphone). It is
  tried for two seconds. With none left the dictation ends, what was said is written, and the pill says why.
- When something else is copied before an app took the paste, the pill still says nothing and now goes away.
- A combination used for push-to-talk forgets its hold after a lock, as a single key does (#11).
- A word boost that failed to load is tried again at a key press, at most once a minute, in the background; no timer and no new
  address.

## D-150: The pill's messages whole, places after a display change, and work off the main thread (#284)
Amends D-38 (when the old clipboard is read) and D-27 (which queue reads the windows), extends D-136 and D-117, applies D-31.
- A message longer than 380 pt takes a second line and stays 4 s. Making the texts shorter would have dropped what to do next.
- When the displays or the Dock change, the pill and the meeting bar go to their place on the display they are on, or on the nearest
  one; a bar you moved stays as far as it fits. macOS moves windows itself then, which doesn't count as moved by you.
- The clean-up of a transcript, undoing a screen word and reading the clipboard before a paste run off the main thread. The windows
  are read on a queue of their own, so the undo waits only for the spell checker. A paste right after another takes over the
  clipboard the first one kept, so a slow app never finds the old contents.
- A text Murmeli puts on the clipboard by itself, because it couldn't be pasted or saved, is for this Mac only and marked like a
  paste, so clipboard managers skip it. A copy you ask for is an ordinary one.
- Putting the clipboard back stays on the main thread: 200 MB took 34 ms on the owner's Mac (2026-12-22).

## D-151: Esc while writing, trying again, and the limit (#289)
Amends D-37 (Esc only until the tail ends), D-42 (what Esc does to a note), D-82 (the screen lock) and D-124 (what a click on the pill does).
- Esc cancels until the text is pasted or saved, also while it is transcribed, rewritten or translated. A note being rewritten is
  dropped by Esc and kept as spoken at a screen lock.
- When a transcription fails, the recording stays in memory for five minutes: the pill offers it for six seconds (a click), the menu
  bar menu as "Transcribe again" for the rest. It is dropped by a retry that works, the next dictation, Esc during a retry, a screen lock and
  quitting, and never written. Five minutes are enough to notice it, and short enough for what was said not to linger.
- 30 seconds before the 10 minutes, and when they are reached, the bubble says so, also with live text off. It is not read out by
  VoiceOver, which the microphone would record.
- The display stays on while a meeting records, since the lock after it ends the meeting. Locking by hand still ends it.
- A retry for a note that was left goes to the end of that note's file, as a dictation into it does.

## D-152: Everyday mistakes caught early, the chart's scale, and VoiceOver (#290)
Amends D-10 (a shorter time deletes at once), D-113 and D-76 (which keys a shortcut field takes) and D-126 (the bars' height).
- History: a shorter "Keep dictations" that would delete dictations asks first and says how many; the setting changes only after
  Delete. A question and not an Undo, as for "Clear history": what goes is gone for good. Nothing to delete, no question.
- Shortcuts: ⌘ alone or ⇧ alone with any key but an F key is refused, and so are ⇧⌘Z, ⇧⌘Q, ⇧⌘3 to 5, ⌃⌘Q and ⌥⌘Esc. Murmeli's
  shortcuts work in every app and take the key away from it, so ⌘V would stop pasting everywhere. A rule and not a list, letters by
  the current keyboard layout. One set before stays until you change it. ⌥ alone and ⌃ alone stay allowed.
- Dictionary: after a word is saved that macOS's spell checker also knows in lowercase ("IT", "Will"), in your spoken languages or
  English, a message says that Murmeli now always writes it this way. It only tells; the word is saved.
- Chart: a scale with 0, a middle and a round top, a hairline at the last two, and the days under the bars: every weekday of 7 days,
  every seventh date of 30, else the months, fewer when they don't fit. The bars are measured against the scale's top.
- VoiceOver reads every message of the pill, also while another app is in front, but never while the microphone listens and not
  "Reading aloud", which the reading itself follows. The menu bar icon's name says what Murmeli does now.
- The two command-line checks that record sound (D-82, D-133) are in the test build only, as only `scripts/test-meeting.sh` needs them.

## D-153: Speech models at a fixed version (2026-12-22)
A new installation downloads the speech model and the word model at a fixed commit (`TranscriptionEngine.speechModelRevision`,
`keywordModelRevision`), as the rewriting model is checked against its hash and FluidAudio fixes the speaker model itself. Until now
it was whatever the repository's `main` held that day, untested with that Murmeli. A model that is already there keeps the version it
has: FluidAudio would otherwise check it against the server at the next start, which fails offline. A newer version is tried with
`Murmeli transcribe` and the tests, then the commit is changed here.

## D-154: Regular files in chosen folders, and a build of its own for the tools (2026-12-22)
Amends D-25 and D-107 (the chosen folders), D-42 and D-54 (the notes), D-10 (the history) and D-28 (the builds).
- **Regular files**: the dictionary's chosen folder and the notes folder can be shared or synced, so Murmeli lists, reads, writes and
  opens only regular files there (`PlainFile`), never a link, an alias or a folder in a file's place, and decides that again right
  before each use; a move into the Murmeli folder leaves everything else where it is. A link in the dictionary's place counts as unreadable: the words loaded last stay (after a restart
  those of Murmeli's own folder), nothing can be edited, moved along or exported, and the Dictionary page says why. Not even a link to a file in the same folder: one rule that is easy to say. Your own link in Murmeli's
  folder stays followed (D-18), since only you write there. Folders are shown with Finder and never "opened".
- **Tools**: `transcribe`, `transcribe-file`, `translate`, `rewrite`, `meeting-speakers`, `website-icon`, `sounds`, `render-previews`
  and `demo` with the UI checks are compiled only with `MURMELI_TOOLS=1` (`Package.swift`), which `TOOLS=1 scripts/build-app.sh` sets,
  into `build/tools/Murmeli.app`: the app as it ships plus the tools, with the same identifier, so it uses the same models. The app
  people install needs none of them. `scripts/check-tools-marker.sh` looks into the binary of every build, a release included, before
  it is signed. A word as the first argument ends the shipped app with a hint and status 64 instead of starting a second Murmeli.
  - Not the test build (D-28): it has its own identifier, permissions and model folder, and hooks that change what is tested.
  - A flag for the Murmeli target only and not `-Xswiftc -D`, so switching between the two compiles that one module again and not
    the libraries.
  - The price: transcription, rewriting, translation and the UI checks run on a build that differs from the shipped one by the
    tools' code. What the shipped code itself does is the same source, and the release stage checks the shipped bundle.
- **History**: a dictation deleted by its time or by a shorter "Keep dictations" is forgotten by "Copy last dictation" and "Paste last
  dictation" too, as one deleted by hand is (#76).
- **Numbers from outside**: an icon size from a web page (1 to 10,000 px) and a cursor, selection or length from another app (0 to
  1,000,000,000) outside what is possible count as not told.

## D-155: Older meetings are shown without their Markdown signs (2026-12-23)
Amends D-138. The owner still saw "#" in meetings recorded before #272 and asked for them to look like notes too.
- When a meeting is opened, `MeetingTranscript.withoutSigns` takes the title's heading sign and the bold signs around each turn's
  name out of the text shown, only in a meeting whose first turn has the old form. Other signs, and every other note, are untouched (D-106).
- Looking changes no file. An edit saves the note as it is shown, so its file then has the new form.
- Taken out of the text and not only drawn invisibly: the cursor, copying and Delete would otherwise stumble over signs nobody sees.
- Accepted risk: a typed note that D-138 already takes for an older meeting is shown, and saved after an edit, without those signs too.
- Rejected: rewriting all older files at once, since they are your files and may be synced or tagged.
- Checked: `MeetingTranscriptTests`, `demo check` (an older meeting shown, left, edited and saved).

## D-156: A click on the pill counts also when its release arrives late (2026-12-23)
Amends D-136. While the pill is held, Murmeli looks 30 times a second whether the button is still down, so a release that never
comes (a system gesture, a lock) ends the hold. On a busy Mac a quick click reaches the panel only after the button is up again, and
that look dropped it before its release arrived: the recording went on. The hold now ends only when the button has been up for half a
second without a release.
- Found by the release checks before 1.2.0 (a real click on a voice note's pill did nothing, once).
- `scripts/test-dictation.sh` clicks once macOS names the pill's window as the one under the pointer, and says so when somebody
  moved the pointer or the pill doesn't take the mouse within 2 s.
- Checked: `demo check` (a click whose release arrives 0.12 s after the button is up stops the recording; it failed before; a lost
  release still ends the hold).

## D-157: The README's pictures come from one command with English content (2026-12-24)
Amends D-36. The main window's pictures mixed German sample texts into an English window, and Notes showed a temporary folder.
- `Murmeli readme-pictures <folder>` (tools build only) draws the pill, at the bottom and at the right, and the main window's
  sections with made-up English content, in light or dark. It gives itself an empty home folder, so the notes' place reads
  `~/Documents/Murmeli/Notes` and nothing of yours is read or changed.
- The pictures of the setup assistant and of Settings → Rewriting stay `render-previews` output.
- The only app icons shown are still those of Mail, Messages and Notes (D-36).
- The README opens with the pill, the main window (light or dark, as the reader's GitHub is) and what is new in the latest version.
- Rejected: English samples in `render-previews` itself, whose German texts check long words and umlauts.

## D-158: A row per translation pair with its state, no download percentage (2026-12-28)
Amends D-52. Settings → Languages listed only the missing pairs, so nothing showed which were downloaded.
- One row per pair from your languages into the target: "Downloaded", "Download…", "Downloading…" or "Not available".
- The Translation framework offers no download progress (checked in the macOS 27 SDK: only installed, supported or
  unsupported), so a spinner shows until the pair is installed, asked once a second only
  while downloading, and again when Murmeli becomes active. A download not finished after 10 minutes brings the button back.

## D-159: A translated dictation names its languages in the history (2026-12-28)
The history showed the translation as if it had been said that way.
- An entry keeps the two language codes, only when the text was translated; a dictation pasted as said has none.
- The row's second line and the export read "14:05 · Mail · German → English". The original text is still not stored.

## D-160: A second key turns push to talk into a translation (2026-12-28)
Amends D-52, whose translate shortcut is press to start and press again.
- A setting of its own, off by default: a modifier key held along with a single-key push to talk. Before or after
  push to talk, at any time of the hold; once added, the dictation stays a translation.
- Push to talk alone stays a plain dictation; a third key makes it a shortcut and cancels, as before.
- Rejected: two-key shortcuts in the recorder (a new shortcut kind for one use), and a letter with push to talk
  (it would be typed into the app).

## D-161: A shortcut that contains the push-to-talk key (#305, 2026-12-28)
Extends D-5 and D-160. macOS swallows a registered combination's key press, so the push-to-talk hold on right ⌥ never learned
that ⌥T was a shortcut: the dictation went on, and the shortcut did nothing.
- A pressed combination counts as a typed key for every held single key, before it acts. Within a second of push to talk the
  recording is dropped without a message, as for ⌥G, and the shortcut runs; a tap of the same key doesn't count.
- Later than that the dictation goes on and the shortcut is ignored; Hands-free ends and pastes it. A shortcut pressed again
  costs a second, a dropped dictation is gone.
- The second runs between the key presses themselves, not until Murmeli handles them: a slow microphone holds the main thread.
- Push to talk already stops a reading, so Read aloud pressed with that same key still down doesn't start it again.
- Rejected: not offering ⇧ under "Translate while talking"; the shortcut's last key tells the two apart.

## D-162: A download outlives its page, and one "not installed" is no proof (#306, 2026-12-28)
Amends D-158.
- What the app knows about each pair (`TranslationPack`) stays while Murmeli runs. A request that ends with an error ends the
  download only when the row is still there, so it was declined; one canceled because the page went leaves the spinner, and
  macOS is asked every second again once the row is back. The 10-minute limit stays the safety net: leaving while macOS's
  question is open can show "Downloading…" that long.
- macOS sometimes reports an installed pair as not installed while the Mac is short of memory (seen in Local CI). A row that
  said "Downloaded" changes only at the third such answer in a row, three seconds apart, as `Murmeli translate` already
  waits; a row without an earlier answer offers "Download…" at once and is asked twice more.
- One button per pair stays (decision in #306): macOS confirms each pair anyway.
- Not proven: what macOS's request does when its page goes, because it needs a real download.

## D-163: The reminder appears by itself only for a meeting app or with a camera on (#310, 2026-12-31)
Amends D-119, whose two flags can't tell a meeting from a voice chat with an assistant, or from another app's dictation: the
reminder came with every one of them. The owner's decision on #310 (option A).
- The microphone and sound together for four seconds stay required. On top, the app is a known meeting app
  (`MeetingApps.known`: meeting apps and work chat apps with meetings, their bundle IDs taken from their installers'
  definitions), or a camera of this Mac is in use. Browsers, assistants, dictation apps and personal messengers aren't in the list.
- The camera is one yes-or-no flag per camera from CoreMediaIO (`CameraUse`, "running somewhere"): it names no app and gives no
  picture. D-119 rejected the camera for that and because many calls run without it; here the audio flags still name the
  app, and meeting apps don't need the camera. It is asked only while offering is on, Murmeli isn't busy and an app outside the list has both
  flags. Tried on macOS 27 in an app signed with Murmeli's entitlements: no permission prompt. A read that fails counts as off.
- Apps are still followed without the camera, so one switched on later brings the reminder then, Cancel holds the calls
  going on, and a camera going off takes nothing away.
- Accepted: a meeting with the camera off, in a browser or an app outside the list, is no longer offered; "Record meeting…"
  records it. A voice chat while another app uses the camera is.
- Rejected: the camera alone (every camera-off meeting lost), and "Not for this app" on the card (asks once per app, and a
  browser is either always or never offered).

## D-164: The meeting reminder is one row, and Murmeli recognizes the app (#311, 2026-12-31)
Amends D-82, D-83, D-117, D-119, D-128 and D-134. The owner wanted no choices on the card, one play button and a much smaller card.
- One row like the recording bar: the reminder to tell the others stays the headline, and "In some places everyone has to agree
  first." is the play button's help. Below the headline stands what will be recorded, because a wrong app must show before the start.
- The card opened from the menu follows the call watch's reads while it is shown, also with offering off (`MeetingAppPick`): an app with
  microphone and sound, the one in front first, then the one longest in its call, then by bundle ID; without a call the app in front
  if it plays sound, else the only one that does; else only the microphone. A call in Safari, whose processes name no app (D-82), gives only the microphone.
  Known meeting apps get no preference: the microphone and sound together already mean a call.
- When Murmeli is in front (the Meetings page), the app that was in front before it counts.
- Play waits for the first answer, for at most 3 s, then records only the microphone: Core Audio that hangs must not hold a meeting.
- Accepted: with offering off, "longest" counts from when the card opened, since Murmeli reads nothing before; a meeting with only the
  microphone can't be forced while an app is in a call, or while one app alone plays sound (a music player during a meeting in the room is recorded too; pause and quit it first).
- One read without the call keeps the app, a second one ends it, as for an offer (D-119).
- The speaker switch moves to Settings → General with its key and value, and like before doesn't sync: each Mac needs the model itself.
- Rejected: keeping the pop-up behind a click on the name (the owner wants no choice), and remembering the last app (it named a
  closed or wrong app).
