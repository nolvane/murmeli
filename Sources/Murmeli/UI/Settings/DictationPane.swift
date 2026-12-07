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

    @State private var microphones: [AudioInputDevice] = []
    @State private var notesFailure: String?

    var body: some View {
        SettingsPane {
            Section {
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pushToTalk, defaultShortcut: .defaultPushToTalk,
                        otherShortcuts: [settings.toggle, settings.pasteLast, settings.note], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Push to talk", detail: "Hold, speak, let go", role: .pushToTalk)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.toggle, defaultShortcut: .defaultToggle,
                        otherShortcuts: [settings.pushToTalk, settings.pasteLast, settings.note], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Hands-free", detail: "Press to start, press again to stop", role: .toggle)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pasteLast, defaultShortcut: .defaultPasteLast,
                        otherShortcuts: [settings.pushToTalk, settings.toggle, settings.note], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Paste last dictation", detail: "Pastes your last dictation again where the cursor is",
                                  role: .pasteLast)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.note, defaultShortcut: .defaultNote,
                        otherShortcuts: [settings.pushToTalk, settings.toggle, settings.pasteLast],
                        onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Voice note", detail: "Press to start, press again to save it as a note", role: .note)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Esc cancels while you dictate. Single modifier keys such as right ⌥ or fn need Accessibility access. If fn opens the emoji picker, change what the 🌐 key does in System Settings > Keyboard.")
                    .settingsFootnote()
            }

            Section {
                LabeledContent("Folder") {
                    Text(verbatim: DictionaryPane.displayPath(of: notesFolder))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: notesFolder.path))
                }
                .uiProbe("notes.folder")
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
                Text("Each note is saved as a Markdown file named with the date, the time and its first words. Nothing is pasted, and notes don't go to the history.")
                    .settingsFootnote()
            }

            Section("Microphone") {
                Picker("Input", selection: $settings.microphoneUID) {
                    Text("System default").tag(String?.none)
                    ForEach(microphones) { device in
                        Text(device.name).tag(String?.some(device.uid))
                    }
                }
                Toggle(isOn: $settings.muteWhileDictating) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mute sound while dictating")
                        Text("Music and videos go quiet while you dictate and are heard again when you stop")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .uiProbe("dictation.mute")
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
