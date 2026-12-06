import MurmeliKit
import SwiftUI

/// The shortcuts, the microphone and muting while dictating.
struct DictationPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager

    @State private var microphones: [AudioInputDevice] = []

    var body: some View {
        SettingsPane {
            Section {
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pushToTalk, defaultShortcut: .defaultPushToTalk,
                        otherShortcuts: [settings.toggle, settings.pasteLast], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Push to talk", detail: "Hold, speak, let go", role: .pushToTalk)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.toggle, defaultShortcut: .defaultToggle,
                        otherShortcuts: [settings.pushToTalk, settings.pasteLast], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Hands-free", detail: "Press to start, press again to stop", role: .toggle)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pasteLast, defaultShortcut: .defaultPasteLast,
                        otherShortcuts: [settings.pushToTalk, settings.toggle], onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Paste last dictation", detail: "Pastes your last dictation again where the cursor is",
                                  role: .pasteLast)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text("Esc cancels while you dictate. Single modifier keys such as right ⌥ or fn need Accessibility access. If fn opens the emoji picker, change what the 🌐 key does in System Settings > Keyboard.")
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
