# Murmeli

Menu bar dictation app for macOS (Apple Silicon, macOS 14+). Swift Package, no Xcode project.

## Stack
- Swift 6 toolchain, Swift 5 language mode, AppKit + SwiftUI.
- Speech: FluidAudio (`traits: ["Diarizer"]`: speech recognition, and speaker separation for meetings, D-83) with Parakeet Ultra (`AsrModelVersion.ultra`) and
  Parakeet CTC 110M for dictionary word boosting (`VocabularyBoostingSession`).
- `Sources/MurmeliKit`: pure, unit-tested logic (dictionary parsing, fillers and self-corrections,
  text post-processing, shortcut model, statistics, history).
- `Sources/Murmeli`: the app. `App/` startup and CLI, `Audio/` capture, `Transcription/` model,
  `Dictation/` flow and dictionary file, `Hotkeys/` shortcuts, `Output/` paste, `Rewriting/` the
  rewriting model (llama.cpp), `Translation/` Apple's translation framework, `Support/` settings, settings sync,
  permissions, updates and logging, `UI/` menu bar, overlay and settings.
- Rewriting by app (#38, D-30): Qwen3.5 4B through llama.cpp's prebuilt `llama.framework` (binary target,
  embedded and signed by `build-app.sh`). Prompt, check and fallback are pure in MurmeliKit
  (`RewritePrompt`, `RewriteCheck`, `RewriteFlow`); the original is pasted whenever a check fails.
  llama.cpp's log stays off and no dictated or rewritten text is logged. Website rules (#79, D-40) read the
  page's host in browsers only, for one dictation, never logged or stored.
- Command-line tools and UI checks (every `Murmeli <command>` below, except `meeting-tap` and
  `meeting-microphone`, which only the test build has, D-152) are only in the tools build, `TOOLS=1 scripts/build-app.sh` →
  `build/tools/Murmeli.app` (D-154); compile with `MURMELI_TOOLS=1 swift build`. Their files are inside `#if MURMELI_TOOLS`.
- `scripts/build-app.sh` assembles and signs `build/Murmeli.app` (Info.plist and entitlements in `Resources/`),
  with Sparkle embedded. `scripts/make-release.sh` makes the notarized disk image, the appcast and the
  Homebrew cask (template in `packaging/homebrew/`) into `dist/`; see `docs/releasing.md`.

## Conventions
- Code, comments, commits and docs in English. User-facing text in English (American spelling, #153), sentence case, translated
  into German, French, Italian and Spanish in `Resources/Localizable.xcstrings` (German without ß, so it
  also reads right in Switzerland; informal "du", French "vous", Italian "tu", Spanish "tú").
  Literal SwiftUI strings are localized automatically; AppKit and computed text use `String(localized:)`;
  helper views take `LocalizedStringKey`, not `String`.
- Audio is never written to disk. No network access except model downloads (the rewriting model only
  after the user turns rewriting on and confirms) and Sparkle's update check, which only release builds
  (`RELEASE=1`, with `SUPublicEDKey`) make, once a day by default and switchable in Settings → About (D-39), and a
  website rule's icon, loaded from that website itself while rewriting is on and Settings → Rewriting is open (#237,
  D-123: https, no cookies, never another site, an IP address, a local name or a name resolving to a local network address;
  `demo check`, `render-previews` and the test build never load one).
  `Murmeli website-icon <host> <file.png>` runs that loader once, by hand.
- Files in the dictionary's chosen folder and the notes folder go through `PlainFile` (D-154): regular files only, never a link,
  checked again right before each read, write and open; folders are shown in Finder, never opened.
- Voice notes (#85, D-42): saved as `.md` files in the Murmeli folder's `Notes` (#200, D-107: `Documents/Murmeli` with
  `Dictionary`, `Notes`, `Settings`; an installation from before keeps its folders until it moves), never pasted,
  never in the history; files are created with `.withoutOverwriting`, off the main thread. With rewriting on,
  `NoteTitle` (MurmeliKit) has the model write the title, checked, with the first words as fallback.
- Settings sync (#121, D-80): off by default; each Mac writes only its own `Murmeli Settings <random ID>.json` into the
  dictionary's chosen folder, with setting values and change times only. A new setting that should sync goes into
  `AppSettings.syncedKeys`, `syncedValues()` and `applySynced(_:_:)`, and into the list in Settings → General.
- Words from corrections (#77, D-41): the field's text around the cursor is read before a paste and when you
  leave the field, kept in memory for that watch only; only word pairs and the added words you removed
  (30 days each) and the AI marks of added entries are stored, in `Corrections.json`. Logs counts only.
- Screen words (#37, D-27): text read from other apps' windows and the words picked from it stay in
  memory for one dictation: never logged (counts and milliseconds only), written or sent, never from
  secure fields or password apps. FluidAudio's own logs stay below error level for that reason.
  Transcripts are stored as before.
- The overlay panel must never take focus (`.nonactivatingPanel`, never key) and lets every click through, except on the
  pill's own shape while it shows: there a click stops a recording, a drag moves it to one of four places (#263, D-136),
  and nothing reaches the app below (#230, D-124).
- The look follows Apple's Human Interface Guidelines and `docs/design.md` (the shared controls, the menu bar icon,
  the pill's colors and motion, departures); a change to the look updates that page in the same pull request. It
  starts from the owner's design system, whose version in the code `docs/design.md` is (D-74).
- Views take the shared styles of `Sources/Murmeli/UI/Style` (#213, D-108: `.buttonStyle(.look)`, `LookPopUp`, `LookSwitch`,
  `LookSegments`, `LookSlider` (#231, D-125), `LookMenu` through `RowMenu` (#228, D-128), `BetaTag` (#267, D-134), `lookField()`, `.font(.look(…))`, `.look(…)` colors; a field in an AppKit table row is
  a `RowField` over a `RowFieldGround`), with `murmeliLook()` inside the body of every
  hosted view; a unit test refuses macOS's default looks. `controls.png` of `render-previews` shows all states.
- `Murmeli transcribe <file>` runs the app's pipeline on a file; use it to test model changes.
- `Murmeli rewrite --input <file.jsonl>` runs rewriting with the real model (`scripts/test-rewriting.sh`).
  `--style-file <file.json>` tries a candidate style that is not in the app (#100, D-44); report only, no baseline.
  A line with an `"instruction"` carries out a spoken edit instruction (#101, D-45, `scripts/test-editing.sh`,
  model test only, not in Local CI). A line with a `"context"` and a `"style"` writes a reply to that message from
  the dictated instruction (#119, D-65, D-89, `scripts/test-replies.sh`, model test only, not in Local CI).
- `scripts/test-custom-style.sh` runs standing instructions for a custom style over the test dictations (#115, D-60;
  model test only, not in Local CI); `Murmeli rewrite` lines take `"keepLanguage": true` for it.
- `scripts/test-mixed-language.sh` measures English terms in German sentences in five variants (#114, D-58, D-88; model
  test only, not in Local CI); `Murmeli transcribe` takes `--context <language>`, `--context-only` and `--sound-aliases <file>`
  for it. `scripts/test-short-words.sh` measures short German words with English on, now and before (D-88).
- `Murmeli translate --input <file.jsonl>` runs the translation step with Apple's framework (#65, D-52,
  `scripts/test-translation.sh`, in Local CI merge; needs macOS 26 and the language pairs installed).
- `Murmeli transcribe-file <file> [--piece-seconds <n>]` runs the app's file transcription (#117, D-78) in pieces;
  `scripts/test-transcription.sh` uses it.
- `Murmeli sounds <folder>` writes Murmeli's own sounds as WAV files to listen to (#150, D-77).
- `scripts/meeting-test/` speaks synthetic meetings with macOS voices and measures transcription and speaker
  separation on them (#112, D-81, `docs/meeting-test.md`); a measurement, not in Local CI.
- In the test build only (D-152): `Murmeli meeting-tap <bundle ID or pid:N> <seconds>` records an app's sound through the meeting's process tap and
  prints it transcribed (#112, D-82, `scripts/test-meeting.sh` in Local CI release). `Murmeli meeting-microphone <seconds>
  [--no-echo]` records the microphone as a meeting does and prints its channels, level and whether it holds speech (#262,
  D-133, also in `scripts/test-meeting.sh`).
- Meetings (#112, D-82): the microphone and one app's sound stay in memory in pieces of at most about 30 s, nothing while paused; only the
  transcript text is written, into the notes folder, while the meeting runs. A reminder comes before every start.
  It stops by itself when the call ends and asks when that isn't sure (#264, D-135, `MeetingEnd`).
  With speaker separation on (#112, D-83), the app's sound stays in memory (16-bit) until Stop, is told apart by
  speaker with FluidAudio's offline diarizer and dropped; the speaker model downloads only after its switch in Settings → General
  is turned on (#311, D-164). The reminder has no choices: `MeetingAppPick` (MurmeliKit) names the app from the call watch's reads. `Murmeli meeting-speakers <audio file>` runs that step on a file (model test, not in Local CI).
- `Murmeli render-previews <folder>` renders the overlay states and settings to PNG; use it to check UI changes.
  Add `-AppleLanguages "(de)"` to render another language, and `light`, `dark`, `light-contrast` or `dark-contrast` and an
  accent color (`FFC600`) after the folder for another look.
- `Murmeli readme-pictures <folder> [light|dark]` draws the README's pictures with made-up English content (D-157); run it for each release.
- Disfluency rules (`Disfluencies.swift`) stay conservative: every new rule gets tests for sentences it
  must leave alone.
  `scripts/test-disfluencies.sh` scores the tuning and held-out sets (`scripts/disfluencies/`) against their
  baseline (#123, D-66); `--record` only when nothing got worse, and the held-out set is never tuned on.
- Statistics store counts only, never dictated text.
- Rewriting prompts (#57, D-32): a change to the style texts, the rules or the worked examples
  (`RewritePrompt`, `NoteTitle`, `scripts/model-test/examples.json`, kept equal to `run.py`; the developer style
  kept equal to `scripts/model-test/developer.json`, #80, D-47, the precise style to `precise.json`, #116, D-62) may make them as detailed as
  the result needs, and must not make the result worse. `scripts/test-rewriting.sh` fails when a language
  and style rewrites fewer or sends more back than `scripts/model-test/baseline.json`; it prints every changed
  result, and a fresh reader reads them all for a changed fact, a lost warning, number or condition, or a
  wrong form of address, before merging. Re-record the baseline (`--record`) only when it got better.
- A change to what Local CI checks updates "What the checks cover" in `docs/releasing.md` in the same pull
  request (#99, D-46).
- A change to what the app reads, stores, logs or sends, or a new download or network request, updates
  `SECURITY.md` ("What Murmeli does with your data") and the README's privacy statements in the same
  pull request (#52).

## Local CI
- `scripts/check.sh` (stages quick, merge, release; light, no simulator).
  - quick: gitleaks, `swift build -Xswiftc -warnings-as-errors` (also emits the localizable strings),
    `scripts/check-translations.swift` (every string translated), `swift test`, `scripts/test-notary.sh` (the
    release script's notarization check against a fake `notarytool`), `scripts/test-release-guards.sh` (its version and update
    key stops, #288, D-146), `scripts/test-voices.sh` (the time limit on
    `say` against a stand-in, #254, D-130), `scripts/test-owner-app.sh` (the installed Murmeli check against stand-in
    apps, #258, D-131), app bundle.
  - merge: builds the tools build (D-154) and adds `scripts/test-transcription.sh`, an end-to-end test that speaks English, German,
    French, Italian and Spanish with macOS voices and checks the transcripts, the dictionary and the
    screen words. Needs the voices Daniel (English, UK), Anna (German), Flo (French, France), Alice
    (Italian), Eddy (German) and Mónica (Spanish, Spain),
    picked by name and locale so any system language works, and the model (downloaded on first run).
    Then `scripts/test-rewriting.sh` (the model test's dictations rewritten in every style and titled as voice
    notes with the real model, 2.7 GB downloaded on the first run, against the recorded baseline), `scripts/test-translation.sh`
    (every language pair translated with Apple's framework, against its baseline, #65) and `scripts/test-ui.sh`, the UI checks (`Murmeli demo check`: every settings page in the sidebar and
    switching between them, the style pickers of Settings → Rewriting, the permissions section and the Accessibility grant, the setup assistant, the main window, the history view, the dictionary table and the menu)
    in five languages, with throwaway settings, unseen: its windows open on a stage beyond every display and the app
    is never activated (activations are only counted), and it fails when a window reaches a display or Murmeli becomes
    active (#190, D-98).
    Then compiles the test build of the end-to-end dictation test (`.build/test-hooks`, not run).
  - release: refuses to start while the installed Murmeli runs (#258, D-131), then adds signature, entitlement and bundle checks, that the app has no test hooks or test model options, and
    `scripts/test-dictation.sh` (#45, D-28): the test build "Murmeli Test" (`TEST_HOOKS=1
    scripts/build-app.sh`, `build/test/`) dictates a spoken clip through both test shortcuts into a text
    field of another app, and fails when a step holds the main thread over 50 ms (D-31). It takes the
    keyboard for about a minute (a few more on the first start of a new test build, while the model is
    prepared), needs an unlocked screen and the one-time Accessibility setup
    in `docs/releasing.md`; without them it fails saying what to fix, before any key is sent. Then `Murmeli demo restore-check` (#260, D-132): a
    minimized window shown again through the Dock's real restore, on the stage and on the display, kept out of the unseen UI
    checks because that restore may make Murmeli active. Then
    `scripts/test-first-start.sh` (#93, D-43): the test build starts with an empty model folder and downloads
    the models from a local mirror of the owner's models (`scripts/model-mirror.py`, 127.0.0.1 only), then
    dictates once; with the mirror stopped it must fail. Then `scripts/test-rewriting-apps.sh` (#95, D-43):
    rewriting by app in stand-in apps with an app rule, a website rule and none, voice notes, and a German clip
    through the translate shortcut (#65, macOS 26, the German to English pair), with the rewriting model from
    Murmeli's Models folder. Then `scripts/test-model-files.sh` (#94, D-43): a test copy of
    the models deleted while the test build runs and after a restart (#83). Then
    `scripts/test-dictionary-folder.sh` (#96, D-43): the dictionary in a chosen folder, adopted, edited and
    reloaded, and a folder that is gone. Then `scripts/test-lock-wake-mic.sh` (#98, D-43): a screen lock during a
    hold, a wake after a lost release, and no microphone. Then `scripts/test-read-aloud.sh` (#132, D-72): selected
    text read silently, stopped by a second press and Esc, nothing selected, and a dictation while reading. Then `scripts/test-meeting.sh` (#112, D-82, D-133): the microphone gives sound, then the
    test build records a player's sound through the process tap and transcribes it (needs the system audio permission once). Then `scripts/test-update.sh` (#97, D-43): "Murmeli
    Update Test" 0.0.1 updates to 0.0.2 through Sparkle from a feed on 127.0.0.1 signed with a key made for the
    run, and refuses a feed signed with another key. The release stage's own checks, except the meeting one and the Dock
    restore, share `scripts/test-session.sh`, the rewriting ones also `scripts/test-stand-ins.sh`.
- Runs on the Mac only: it builds and runs a macOS app and needs the speech model on disk.

## Releasing
- Version: `CFBundleShortVersionString` in `Resources/Info.plist`, semantic versions. The build number is
  the commit count, set by `scripts/make-release.sh`, which refuses a version that differs from Info.plist or already
  has a tag (#288, D-146): set the next version before the first test build after a release.
- The release issue gets "What the checks cover" from `docs/releasing.md`, copied from the commit the test build was
  built from, next to "What to try" (#99, D-46); never in the release notes.
- `CHANGELOG.md` (Keep a Changelog). Release notes: `packaging/release-notes/<version>.md`, in English,
  because Sparkle's update window shows that one file as it is; translations go in the release issue.
- Test build: `scripts/make-release.sh <version> packaging/release-notes/<version>.md` on `origin/main`
  builds the notarized disk image, the appcast and the cask into `dist/`. That disk image, installed by
  hand, is the test build; there is no beta channel.
- Publish the tested build, never a rebuild: tag `v<version>` on the built commit, push the tag, then
  `gh release create v<version> --verify-tag --draft` with `dist/updates/Murmeli-<version>.dmg` and
  `dist/updates/appcast.xml` and the version's changelog section as notes, and publish the draft.
  Installed copies update from that GitHub release, so tag and release are made when publishing.
- Homebrew: `dist/murmeli.rb` becomes `Casks/murmeli.rb` in `nolvane/homebrew-tap`, through a pull request.
- Details and the one-time setup: `docs/releasing.md`.
