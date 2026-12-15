import AppKit
import MurmeliKit
import SwiftUI

/// The shortcuts, the microphone and muting while dictating.
struct DictationPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager
    /// A single key as a shortcut needs Accessibility access; its row says so (#215).
    @ObservedObject var permissions: Permissions
    /// Word boost, words on screen and words from corrections (#169); nil where a picture leaves them out.
    var words: WordsSection?

    @State private var microphones: [AudioInputDevice] = []

    var body: some View {
        SettingsPane {
            Section {
                ForEach(HotkeyManager.Role.allCases.filter(\.isAvailable), id: \.self) { role in
                    ShortcutRow(role: role, settings: settings, hotkeys: hotkeys, permissions: permissions)
                        .settingsItem(role.item)
                }
            } header: {
                HeadingWithHelp("Shortcuts", .shortcuts)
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
                    DetailLabel(title: "Mute sound while dictating", detail: "Music and videos go quiet until you stop.")
                }
                .uiProbe("dictation.mute")
                .settingsItem(.muteWhileDictating)
            }

        }
        .onAppear {
            microphones = AudioDevices.inputDevices()
            permissions.refresh()
        }
    }
}
