import AppKit
import MurmeliKit
import SwiftUI

/// Permissions, behaviour and the app's own language.
struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: Permissions
    /// Settings sync between Macs (#121, D-80); nil where a picture or check leaves it out.
    var sync: SettingsSyncer?

    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        SettingsPane {
            permissionsSection

            Section {
                Toggle(isOn: $settings.removeDisfluencies) {
                    HStack(spacing: DesignScale.s) {
                        Text("Remove filler words and self-corrections")
                        HelpButton(topic: .fillers)
                    }
                }
                .settingsItem(.removeFillers)
                Toggle("Show live text while speaking", isOn: $settings.livePreview)
                    .settingsItem(.liveText)
                Toggle("Add a space when continuing a sentence", isOn: $settings.smartSpacing)
                    .settingsItem(.smartSpacing)
                Toggle("Capitalize the start of a sentence", isOn: $settings.capitalizeSentenceStart)
                    .settingsItem(.capitalize)
                Toggle("Restore the clipboard after pasting", isOn: $settings.restoreClipboard)
                    .settingsItem(.restoreClipboard)
                Toggle("Play sounds", isOn: $settings.playSounds)
                    .settingsItem(.playSounds)
                // The speed the time saved in Statistics is counted with (#203, D-102; there since D-23).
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
                .settingsItem(.typingSpeed)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                    .settingsItem(.openAtLogin)
                if let launchError {
                    Text(launchError).font(.callout).foregroundStyle(.red)
                }
            } header: {
                Text("Behavior")
            } footer: {
                Text("Filler words are sounds like \u{201C}ähm\u{201D} or \u{201C}uh\u{201D}, an English \u{201C}like\u{201D} or \u{201C}you know\u{201D} between commas, a \u{201C}So,\u{201D} at the start of a sentence and a small word said twice (\u{201C}the the\u{201D}). When you correct yourself (\u{201C}at 3, no, at 4\u{201D}), only the correction is written. Say \u{201C}new paragraph\u{201D} or \u{201C}new line\u{201D} on its own for a break, and \u{201C}comma\u{201D}, \u{201C}period\u{201D}, \u{201C}question mark\u{201D}, \u{201C}exclamation mark\u{201D} or \u{201C}colon\u{201D} on its own for the sign. For a list, say \u{201C}numbered list\u{201D}, then \u{201C}first\u{201D}, \u{201C}second\u{201D} and so on before each item.")
                    .settingsFootnote()
            }

            if let sync {
                SyncSection(settings: settings, sync: sync, dictionaryStore: sync.dictionaryStoreForView)
            }

            Section {
                Picker("App language", selection: $settings.appLanguage) {
                    Text("Same as macOS").tag(String?.none)
                    ForEach(AppSettings.languages) { language in
                        Text(verbatim: language.name).tag(String?.some(language.code))
                    }
                }
                .settingsItem(.appLanguage)
                if settings.languageNeedsRestart {
                    HStack {
                        Text("Restart \(AppInfo.name) to use the new language.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart now") { AppRelauncher.relaunch() }
                    }
                }
            }
        }
        .onAppear {
            launchAtLogin = LaunchAtLogin.isEnabled
            permissions.refresh()
        }
    }

    private var permissionsSection: some View {
        Section {
            MicrophonePermissionRow(permissions: permissions)
                .settingsItem(.microphone)
            AccessibilityPermissionRow(permissions: permissions)
                .settingsItem(.accessibility)
        } header: {
            Text("Permissions")
        } footer: {
            Text("Audio never leaves your Mac. After allowing Accessibility, Murmeli picks it up within a few seconds.")
                .settingsFootnote()
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            launchError = nil
        } catch {
            launchError = String(localized: "Could not change this: \(error.localizedDescription)")
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }
}

/// "Sync between Macs" (#121, D-80): the dictionary's folder and the switch that syncs settings through it, with what
/// syncs and what stays on this Mac (AC5). The folder is chosen here since the dictionary moved to the main window
/// (#169, D-86).
struct SyncSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var sync: SettingsSyncer
    @ObservedObject var dictionaryStore: DictionaryStore

    @State private var failure: String?

    var body: some View {
        Section {
            LabeledContent("Folder") {
                if let folder = sync.folder {
                    Text(verbatim: DictionaryPane.displayPath(of: folder))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: folder.path))
                } else {
                    Text("None chosen").foregroundStyle(.secondary)
                }
            }
            .settingsItem(.syncFolder)
            HStack {
                Button("Choose folder…") { chooseFolder() }
                    .uiProbe("general.chooseFolder")
                if dictionaryStore.usesCustomFolder {
                    Button("Use default folder") { useDefaultFolder() }
                }
                Spacer()
            }
            // On one row, not the section, whose modifiers would go to each of its rows.
            .alert(String(localized: "Could not change the dictionary"), isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
            Toggle("Sync settings through this folder", isOn: Binding(
                get: { settings.syncSettings && sync.folder != nil },
                set: { settings.syncSettings = $0 }))
                .disabled(sync.folder == nil)
                .uiProbe("general.sync")
                .settingsItem(.syncSettings)
            if sync.folder == nil {
                Text("Choose a folder first, for example one in iCloud Drive, on each Mac.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if settings.syncSettings, sync.isWaiting {
                Label("The folder can't be reached or isn't downloaded yet. Changes are kept on this Mac and sync once it is back.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Sync between Macs")
        } footer: {
            Text("The dictionary, replacements and snippets are in this folder. With sync on, so are your spoken languages, the behavior and rewriting settings with their app and website rules, the voice note style, the translation language, the read-aloud voices and speed, how long dictations are kept and the app language (after a restart). Shortcuts, the microphone and the folders stay on each Mac. The history, statistics and models never go there.")
                .settingsFootnote()
        }
    }

    /// D-25: the chosen folder's own dictionary counts; an empty folder gets a copy of this one.
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = dictionaryStore.fileURL.deletingLastPathComponent()
        panel.prompt = String(localized: "Use this folder")
        panel.message = String(localized: "Murmeli uses the dictionary in this folder, or puts a copy of yours there.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let isDefault = dictionaryStore.isDefaultFolder(folder)
        do {
            try dictionaryStore.choose(folder, settings: settings)
        } catch {
            failure = isDefault
                ? String(localized: "The shared dictionary could not be copied back, so Murmeli uses this Mac's dictionary as it was.")
                : DictionaryPane.message(for: error)
        }
    }

    private func useDefaultFolder() {
        defer { settings.dictionaryFolder = nil }
        do {
            try dictionaryStore.useDefaultFolder()
        } catch {
            failure = String(localized: "The shared dictionary could not be copied back, so Murmeli uses this Mac's dictionary as it was.")
        }
    }
}

