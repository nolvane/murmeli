# Murmeli

Menu bar dictation app for macOS (Apple Silicon, macOS 14+). Swift Package, no Xcode project.

## Stack
- Swift 6 toolchain, Swift 5 language mode, AppKit + SwiftUI.
- Speech: FluidAudio (`traits: []`, ASR only) with Parakeet Ultra (`AsrModelVersion.ultra`) and
  Parakeet CTC 110M for dictionary word boosting (`VocabularyBoostingSession`).
- `Sources/MurmeliKit`: pure, unit-tested logic (dictionary parsing, fillers and self-corrections,
  text post-processing, shortcut model, statistics, history).
- `Sources/Murmeli`: the app. `App/` startup and CLI, `Audio/` capture, `Transcription/` model,
  `Dictation/` flow and dictionary file, `Hotkeys/` shortcuts, `Output/` paste, `UI/` menu bar,
  overlay and settings.
- `scripts/build-app.sh` assembles and signs `build/Murmeli.app` (Info.plist and entitlements in `Resources/`),
  with Sparkle embedded. `scripts/make-release.sh` makes the notarized disk image, the appcast and the
  Homebrew cask (template in `packaging/homebrew/`) into `dist/`; see `docs/releasing.md`.

## Conventions
- Code, comments, commits and docs in English. User-facing text in English, sentence case, translated
  into German, French, Italian and Spanish in `Resources/Localizable.xcstrings` (German without ß, so it
  also reads right in Switzerland; informal "du", French "vous", Italian "tu", Spanish "tú").
  Literal SwiftUI strings are localized automatically; AppKit and computed text use `String(localized:)`;
  helper views take `LocalizedStringKey`, not `String`.
- Audio is never written to disk. No network access except model downloads and Sparkle's update
  check, which only release builds (`RELEASE=1`, with `SUPublicEDKey`) make, and only with permission.
- The overlay panel must never take focus (`.nonactivatingPanel`, `ignoresMouseEvents`).
- `Murmeli transcribe <file>` runs the app's pipeline on a file; use it to test model changes.
- `Murmeli render-previews <folder>` renders the overlay states and settings to PNG; use it to check UI changes.
  Add `-AppleLanguages "(de)"` to render another language.
- Disfluency rules (`Disfluencies.swift`) stay conservative: every new rule gets tests for sentences it
  must leave alone.
- Statistics store counts only, never dictated text.

## Local CI
- `scripts/check.sh` (stages quick, merge, release; light, no simulator).
  - quick: gitleaks, `swift build -Xswiftc -warnings-as-errors` (also emits the localizable strings),
    `scripts/check-translations.swift` (every string translated), `swift test`, app bundle.
  - merge: adds `scripts/test-transcription.sh`, an end-to-end test that speaks English, German,
    French and Italian with macOS voices and checks the transcripts and the dictionary. Needs the
    voices Daniel, Anna, Flo (French (France)) and Alice, and the model (downloaded on first run).
  - release: adds signature, entitlement and bundle checks.
- Runs on the Mac only: it builds and runs a macOS app and needs the speech model on disk.
