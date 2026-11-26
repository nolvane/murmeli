# Murmeli

Menu bar dictation app for macOS (Apple Silicon, macOS 14+). Swift Package, no Xcode project.

## Stack
- Swift 6 toolchain, Swift 5 language mode, AppKit + SwiftUI.
- Speech: FluidAudio (`traits: []`, ASR only) with Parakeet Ultra (`AsrModelVersion.ultra`) and
  Parakeet CTC 110M for dictionary word boosting (`VocabularyBoostingSession`).
- `Sources/MurmeliKit`: pure, unit-tested logic (dictionary parsing, text post-processing, shortcut model).
- `Sources/Murmeli`: the app. `App/` startup and CLI, `Audio/` capture, `Transcription/` model,
  `Dictation/` flow and dictionary file, `Hotkeys/` shortcuts, `Output/` paste, `UI/` menu bar,
  overlay and settings.
- `scripts/build-app.sh` assembles and signs `build/Murmeli.app` (Info.plist and entitlements in `Resources/`).

## Conventions
- Code, comments, commits and docs in English. User-facing text in English, sentence case.
- Audio is never written to disk. No network access except model downloads.
- The overlay panel must never take focus (`.nonactivatingPanel`, `ignoresMouseEvents`).
- `Murmeli transcribe <file>` runs the app's pipeline on a file; use it to test model changes.
- `Murmeli render-previews <folder>` renders the overlay states and settings to PNG; use it to check UI changes.

## Local CI
- `scripts/check.sh` (stages quick, merge, release; light, no simulator).
  - quick: gitleaks, `swift build -Xswiftc -warnings-as-errors`, `swift test`, app bundle.
  - merge: adds `scripts/test-transcription.sh`, an end-to-end test that speaks English, German,
    French and Italian with macOS voices and checks the transcripts and the dictionary. Needs the
    voices Daniel, Anna, Flo (French (France)) and Alice, and the model (downloaded on first run).
  - release: adds signature, entitlement and bundle checks.
- Runs on the Mac only: it builds and runs a macOS app and needs the speech model on disk.
