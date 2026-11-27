import MurmeliKit
import SwiftUI

/// The two shortcuts, the microphone and the statistics of your dictations.
struct DictationPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager
    @ObservedObject var stats: StatsStore

    @State private var microphones: [AudioInputDevice] = []
    @State private var confirmingStatsReset = false

    var body: some View {
        SettingsPane {
            Section {
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.pushToTalk, defaultShortcut: .defaultPushToTalk,
                        otherShortcut: settings.toggle, onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Push to talk", detail: "Hold, speak, let go", role: .pushToTalk)
                }
                LabeledContent {
                    ShortcutRecorder(
                        shortcut: $settings.toggle, defaultShortcut: .defaultToggle,
                        otherShortcut: settings.pushToTalk, onRecordingChange: { hotkeys.isPaused = $0 })
                } label: {
                    shortcutLabel("Hands-free", detail: "Press to start, press again to stop", role: .toggle)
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
            }

            Section {
                LabeledContent("Your typing speed") {
                    HStack(spacing: 6) {
                        TextField("Your typing speed", value: $settings.typingWordsPerMinute, format: .number)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 52)
                        Text("words per minute").foregroundStyle(.secondary)
                        Stepper("Your typing speed", value: $settings.typingWordsPerMinute,
                                in: DictationStats.typingWordsPerMinuteRange, step: 5)
                            .labelsHidden()
                    }
                }
                HStack {
                    Spacer()
                    Button("Reset statistics…") { confirmingStatsReset = true }
                        .disabled(stats.stats.totalWords == 0)
                }
            } header: {
                Text("Statistics")
            } footer: {
                Text("The statistics are in the menu bar menu. Time saved compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                    .settingsFootnote()
            }
            .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
                Button("Reset", role: .destructive) { stats.reset() }
            } message: {
                Text("All counts start again from zero.")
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
    }
}
