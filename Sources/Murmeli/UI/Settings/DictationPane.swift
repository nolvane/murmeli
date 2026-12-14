import AppKit
import MurmeliKit
import SwiftUI

/// The shortcuts, the microphone and muting while dictating.
struct DictationPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager
    /// Where voice notes go when no folder is chosen (#85, D-42). The pane only shows the path; it touches the
    /// folder only through "Show in Finder" and choosing a folder.
    /// Word boost, words on screen and words from corrections (#169); nil where a picture leaves them out.
    var words: WordsSection?

    @State private var microphones: [AudioInputDevice] = []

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

            Section("Microphone") {
                LabeledContent("Input") {
                    LookPopUp(String(localized: "Input"), selection: $settings.microphoneUID, groups: [
                        [.init(String(localized: "System default"), String?.none)],
                        microphones.map { .init($0.name, String?.some($0.uid)) },
                    ])
                }
                .settingsItem(.microphoneInput)
                Toggle(isOn: $settings.muteWhileDictating) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mute sound while dictating")
                        Text("Music and videos go quiet while you dictate and are heard again when you stop")
                            .font(.look(.help)).foregroundStyle(.look(.textSecondary))
                    }
                }
                .uiProbe("dictation.mute")
                .settingsItem(.muteWhileDictating)
            }

        }
        .onAppear { microphones = AudioDevices.inputDevices() }
    }

    private func shortcutLabel(_ title: LocalizedStringKey, detail: LocalizedStringKey, role: HotkeyManager.Role) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.look(.help)).foregroundStyle(.look(.textSecondary))
            if hotkeys.unavailable.contains(role) {
                Text("Used by another app, pick a different one").font(.look(.help)).foregroundStyle(.look(.danger))
            }
        }
        .uiProbe("shortcut.row", item: String(describing: role))
    }
}
