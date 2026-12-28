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

    /// The microphones connected now; stand-ins on `demo check`.
    var listMicrophones: () -> [AudioInputDevice] = AudioDevices.inputDevices

    @State private var microphones: [AudioInputDevice] = []

    private func connected(_ uid: String?) -> AudioInputDevice? { uid.flatMap { uid in microphones.first { $0.uid == uid } } }

    /// The connected ones, and the chosen one also while it isn't, so the menu is never empty (#286, D-145).
    private var choices: [(name: String, uid: String)] {
        var all = microphones.map { (name: $0.name, uid: $0.uid) }
        if let chosen = settings.microphoneUID, connected(chosen) == nil {
            let name = settings.microphoneName.map { String(localized: "\($0) (not connected)") }
                ?? String(localized: "Chosen microphone (not connected)")
            all.append((name: name, uid: chosen))
        }
        return all
    }

    private func choose(_ uid: String?) {
        settings.microphoneUID = uid
        if let name = connected(uid)?.name { settings.microphoneName = name }
    }

    /// The second key that turns push-to-talk into a translation (D-160); only with a single key for push-to-talk.
    private var translateKeyRow: some View {
        let talk = settings.pushToTalk?.modifierKey
        let keys = ModifierKey.allCases.filter { $0.flag != talk?.flag }
        return LabeledContent {
            LookPopUp(String(localized: "Translate while talking"),
                      selection: Binding(get: { settings.translateKey }, set: { settings.translateKey = $0 }), groups: [
                        [.init(String(localized: "Off", comment: "A shortcut that is turned off"), ModifierKey?.none)],
                        keys.map { .init(KeyNames.name(for: $0), ModifierKey?.some($0)) },
                      ])
            .disabled(talk == nil)
        } label: {
            DetailLabel(title: "Translate while talking",
                        detail: talk == nil ? "Needs a single key for push to talk."
                            : "Hold this key too while you push to talk.")
        }
        .uiProbe("dictation.translateKey")
        .settingsItem(.translateKey)
    }

    var body: some View {
        SettingsPane {
            Section {
                ForEach(HotkeyManager.Role.allCases.filter(\.isAvailable), id: \.self) { role in
                    ShortcutRow(role: role, settings: settings, hotkeys: hotkeys, permissions: permissions)
                        .settingsItem(role.item)
                    if role == .translate { translateKeyRow }
                }
            } header: {
                HeadingWithHelp("Shortcuts", .shortcuts)
            }

            // The dictionary's switches (#169, D-86): set once, so they stay in Settings while the lists moved to
            // the main window.
            if let words { words }

            Section("Microphone") {
                LabeledContent("Input") {
                    LookPopUp(String(localized: "Input"), selection: Binding(get: { settings.microphoneUID }, set: { choose($0) }), groups: [
                        [.init(String(localized: "System default"), String?.none)],
                        choices.map { .init($0.name, String?.some($0.uid)) },
                    ])
                }
                .uiProbeValue("dictation.microphones", value: choices.map(\.name).joined(separator: "|"))
                .settingsItem(.microphoneInput)
                Toggle(isOn: $settings.muteWhileDictating) {
                    DetailLabel(title: "Mute sound while dictating", detail: "Music and videos go quiet until you stop.")
                }
                .uiProbe("dictation.mute")
                .settingsItem(.muteWhileDictating)
            }

        }
        .onAppear {
            microphones = listMicrophones()
            // An installation from before the name was kept learns it here.
            if let name = connected(settings.microphoneUID)?.name, name != settings.microphoneName { settings.microphoneName = name }
            permissions.refresh()
        }
    }
}
