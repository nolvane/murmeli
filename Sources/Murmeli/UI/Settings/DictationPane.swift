import AppKit
import MurmeliKit
import SwiftUI

/// The shortcuts, the microphone and muting while dictating.
struct DictationPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager
    /// Where voice notes go when no folder is chosen (#85, D-42). The pane only shows the path; it touches the
    /// folder only through "Show in Finder" and choosing a folder.
    var notesDefaultFolder: URL = NoteStore.documentsFolder
    /// Word boost, words on screen and words from corrections (#169); nil where a picture leaves them out.
    var words: WordsSection?

    @State private var microphones: [AudioInputDevice] = []
    @State private var notesFailure: String?
    /// Language pairs into the translation target that macOS hasn't downloaded yet (#65, D-52).
    @State private var missingLanguages: [TranslationPair] = []

    var body: some View {
        SettingsPane {
            Section {
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pushToTalk, defaultShortcut: .defaultPushToTalk,
                        otherShortcuts: [settings.toggle, settings.pasteLast, settings.note, settings.translate, settings.readAloud], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Push to talk", detail: "Hold, speak, let go", role: .pushToTalk)
                }
                .settingsItem(.pushToTalk)
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.toggle, defaultShortcut: .defaultToggle,
                        otherShortcuts: [settings.pushToTalk, settings.pasteLast, settings.note, settings.translate, settings.readAloud], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Hands-free", detail: "Press to start, press again to stop", role: .toggle)
                }
                .settingsItem(.handsFree)
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pasteLast, defaultShortcut: .defaultPasteLast,
                        otherShortcuts: [settings.pushToTalk, settings.toggle, settings.note, settings.translate, settings.readAloud], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Paste last dictation", detail: "Pastes your last dictation again where the cursor is",
                                  role: .pasteLast)
                }
                .settingsItem(.pasteLast)
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.note, defaultShortcut: .defaultNote,
                        otherShortcuts: [settings.pushToTalk, settings.toggle, settings.pasteLast, settings.translate, settings.readAloud],
                        onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Voice note", detail: "Press to start, press again to save it as a note", role: .note)
                }
                .settingsItem(.voiceNoteShortcut)
                // Translation (#65, D-52): its own shortcut, with the Apple Translation framework of macOS 26.
                if AppleTranslator.isAvailable {
                    LabeledContent {
                        ShortcutRecorder(
                            shortcut: $settings.translate, defaultShortcut: .defaultTranslate,
                            otherShortcuts: [settings.pushToTalk, settings.toggle, settings.pasteLast, settings.note, settings.readAloud],
                            onRecordingChange: { hotkeys.isPaused = $0 })
                    } label: {
                        shortcutLabel("Translate", detail: "Press to start, press again to paste it translated",
                                      role: .translate)
                    }
                    .settingsItem(.translateShortcut)
                }
                // Read aloud (#132, D-72): the selected text in any app, with macOS's voices.
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.readAloud, defaultShortcut: .defaultReadAloud,
                        otherShortcuts: [settings.pushToTalk, settings.toggle, settings.pasteLast, settings.note,
                                         settings.translate],
                        onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Read aloud", detail: "Reads the selected text; press again or Esc to stop",
                                  role: .readAloud)
                }
                .settingsItem(.readAloud)
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Esc cancels while you dictate. Single modifier keys such as right ⌥ or fn need Accessibility access. If fn opens the emoji picker, change what the 🌐 key does in System Settings > Keyboard.")
                    .settingsFootnote()
            }

            // The dictionary's switches (#169, D-86): set once, so they stay in Settings while the lists moved to
            // the main window.
            if let words { words }

            Section {
                LabeledContent("Folder") {
                    Text(verbatim: DictionaryPane.displayPath(of: notesFolder))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: notesFolder.path))
                }
                .uiProbe("notes.folder")
                .settingsItem(.notesFolder)
                HStack {
                    Button("Choose folder…") { chooseNotesFolder() }
                    Button("Show in Finder") { showNotesFolder() }
                    if settings.notesFolder != nil {
                        Button("Use default folder") { settings.notesFolder = nil }
                    }
                    Spacer()
                }
            } header: {
                Text("Voice notes")
            } footer: {
                Text("Each note is saved as a Markdown file named with the date, the time and a short title. Nothing is pasted, and notes don't go to the history.")
                    .settingsFootnote()
            }

            // What the translate shortcut writes in, and the languages macOS still has to download (#65, D-52).
            Section {
                if AppleTranslator.isAvailable {
                    Picker("Translate into", selection: $settings.translationTarget) {
                        ForEach(TranslateFlow.targets, id: \.self) { language in
                            Text(verbatim: TranslationPair.name(language)).tag(language)
                        }
                    }
                    .uiProbe("translation.target")
                    .settingsItem(.translateInto)
                    if #available(macOS 26, *), !missingLanguages.isEmpty {
                        TranslationDownload(pairs: missingLanguages) { refreshMissingLanguages() }
                    }
                } else {
                    Label("Translating needs macOS 26 or later.", systemImage: "character.bubble")
                        .foregroundStyle(.secondary)
                        .uiProbe("translation.unavailable")
                }
            } header: {
                Text("Translation")
            } footer: {
                Text("Dictations with the translate shortcut are translated on this Mac, with languages macOS downloads once, and checked: a translation that changes a number, a name, a time, a warning or a condition is pasted as you said it. Nothing is sent anywhere.")
                    .settingsFootnote()
            }
            .task(id: [settings.translationTarget] + settings.spokenLanguages) { refreshMissingLanguages() }

            Section("Microphone") {
                Picker("Input", selection: $settings.microphoneUID) {
                    Text("System default").tag(String?.none)
                    ForEach(microphones) { device in
                        Text(device.name).tag(String?.some(device.uid))
                    }
                }
                .settingsItem(.microphoneInput)
                Toggle(isOn: $settings.muteWhileDictating) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mute sound while dictating")
                        Text("Music and videos go quiet while you dictate and are heard again when you stop")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .uiProbe("dictation.mute")
                .settingsItem(.muteWhileDictating)
            }

        }
        .onAppear { microphones = AudioDevices.inputDevices() }
        .alert(String(localized: "Could not use this folder"), isPresented: Binding(
            get: { notesFailure != nil }, set: { if !$0 { notesFailure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notesFailure ?? "")
        }
    }

    private var notesFolder: URL {
        settings.notesFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? notesDefaultFolder
    }

    private func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Use this folder")
        panel.message = String(localized: "Murmeli saves your voice notes in this folder.")
        // The default folder may not exist yet: start in its parent then.
        panel.directoryURL = FileManager.default.fileExists(atPath: notesFolder.path) ? notesFolder
            : notesFolder.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // A test write now, so macOS asks for access here and not during a note.
        Task.detached {
            let writable = NoteStore.tryWriting(in: url)
            await MainActor.run {
                if writable {
                    settings.notesFolder = url.path
                } else {
                    notesFailure = String(localized: "Murmeli can't write to this folder. Choose another one.")
                }
            }
        }
    }

    private func showNotesFolder() {
        let folder = notesFolder
        let isDefault = settings.notesFolder == nil
        Task.detached {
            if isDefault { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        }
    }

    /// Your languages that can be translated, or all of them when Murmeli detects any language (none set).
    private var translationSources: [String] {
        guard !settings.spokenLanguages.isEmpty else { return TranslateFlow.sources }
        let spoken = Set(settings.spokenLanguages.map(SpeechLanguages.baseCode))
        return TranslateFlow.sources.filter(spoken.contains)
    }

    private func refreshMissingLanguages() {
        let target = settings.translationTarget, sources = translationSources
        Task {
            missingLanguages = await AppleTranslator.missing(sources: sources, target: target)
                .map { TranslationPair(source: $0, target: target) }
        }
    }

    private func shortcutLabel(_ title: LocalizedStringKey, detail: LocalizedStringKey, role: HotkeyManager.Role) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary)
            if hotkeys.unavailable.contains(role) {
                Text("Used by another app, pick a different one").font(.callout).foregroundStyle(.red)
            }
        }
        .uiProbe("shortcut.row", item: String(describing: role))
    }
}
