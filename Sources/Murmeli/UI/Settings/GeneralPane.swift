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
            // The Murmeli folder first (#200, AC1).
            if let sync {
                SyncSection(settings: settings, sync: sync, dictionaryStore: sync.dictionaryStoreForView, folders: sync.folders)
            }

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
                    HStack(spacing: DesignScale.s) {
                        TextField("Your typing speed", value: $settings.typingWordsPerMinute, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .lookField()
                            .frame(width: 56)
                        Text("words per minute").foregroundStyle(.look(.textSecondary))
                        Stepper("Your typing speed", value: $settings.typingWordsPerMinute,
                                in: DictationStats.typingWordsPerMinuteRange, step: 5)
                            .labelsHidden()
                            .systemControlRing()
                    }
                }
                .settingsItem(.typingSpeed)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                    .settingsItem(.openAtLogin)
                if let launchError {
                    Text(launchError).font(.look(.help)).foregroundStyle(.look(.danger))
                }
            } header: {
                Text("Behavior")
            } footer: {
                Text("Filler words are sounds like \u{201C}ähm\u{201D} or \u{201C}uh\u{201D}, an English \u{201C}like\u{201D} or \u{201C}you know\u{201D} between commas, a \u{201C}So,\u{201D} at the start of a sentence and a small word said twice (\u{201C}the the\u{201D}). When you correct yourself (\u{201C}at 3, no, at 4\u{201D}), only the correction is written. Say \u{201C}new paragraph\u{201D} or \u{201C}new line\u{201D} on its own for a break, and \u{201C}comma\u{201D}, \u{201C}period\u{201D}, \u{201C}question mark\u{201D}, \u{201C}exclamation mark\u{201D} or \u{201C}colon\u{201D} on its own for the sign. For a list, say \u{201C}numbered list\u{201D}, then \u{201C}first\u{201D}, \u{201C}second\u{201D} and so on before each item.")
                    .settingsFootnote()
            }

            Section {
                LabeledContent("App language") {
                    LookPopUp(String(localized: "App language"), selection: $settings.appLanguage, groups: [
                        [.init(String(localized: "Same as macOS"), String?.none)],
                        AppSettings.languages.map { .init($0.name, String?.some($0.code)) },
                    ])
                }
                .settingsItem(.appLanguage)
                if settings.languageNeedsRestart {
                    HStack {
                        Text("Restart \(AppInfo.name) to use the new language.")
                            .font(.look(.help)).foregroundStyle(.look(.textSecondary))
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
            MicrophonePermissionRow(permissions: permissions, isMain: true)
                .settingsItem(.microphone)
            AccessibilityPermissionRow(permissions: permissions, isMain: permissions.microphone == .authorized)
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
/// Settings → General → Murmeli folder (#200, D-107): one folder for the dictionary, the voice notes and the synced
/// settings, and the switch that syncs settings through it. Before one is chosen, where the files are now and the move.
struct SyncSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var sync: SettingsSyncer
    @ObservedObject var dictionaryStore: DictionaryStore
    @ObservedObject var folders: MurmeliFolderModel

    /// The folder a move or Change… asks about, with the number of notes it takes along.
    @State private var asking: (root: URL, notes: Int)?

    var body: some View {
        Section {
            LabeledContent("Folder") {
                if let root = folders.root {
                    Text(verbatim: DictionaryPane.displayPath(of: root))
                        .foregroundStyle(.look(.textSecondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: root.path))
                } else {
                    Text("None yet").foregroundStyle(.look(.textSecondary))
                }
            }
            .uiProbe("general.murmeliFolder")
            .settingsItem(.murmeliFolder)
            if folders.root == nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your dictionary is in \(DictionaryPane.displayPath(of: folders.dictionaryFolder)).")
                    Text("Your voice notes are in \(DictionaryPane.displayPath(of: folders.notesFolder)).")
                }
                .font(.look(.help)).foregroundStyle(.look(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
                .uiProbe("general.currentPlaces")
            } else if !folders.isReachable {
                Label("The Murmeli folder can't be reached. Murmeli uses the dictionary it loaded last, and voice notes can't be saved until the folder is back.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("general.folderGone")
            }
            HStack {
                if folders.root == nil {
                    Button("Move into the Murmeli folder…") { ask(folders.proposedRoot) }
                        .uiProbe("general.move")
                    Button("Choose folder…") { choose() }
                } else {
                    Button("Change…") { choose() }
                        .uiProbe("general.chooseFolder")
                    Button("Show in Finder") {
                        if let root = folders.root { NSWorkspace.shared.activateFileViewerSelecting([root]) }
                    }
                    .disabled(!folders.isReachable)
                }
                if folders.isMoving { ProgressView().controlSize(.small) }
                Spacer()
            }
            .disabled(folders.isMoving)
            // On one row, not the section, whose modifiers would go to each of its rows.
            .alert(String(localized: "Move into the Murmeli folder?"), isPresented: Binding(
                get: { asking != nil }, set: { if !$0 { asking = nil } }
            ), presenting: asking) { asked in
                Button("Move") { Task { await folders.use(asked.root) } }
                Button("Cancel", role: .cancel) {}
            } message: { asked in
                Text(Self.question(root: asked.root, notes: asked.notes))
            }
            .alert(String(localized: "Could not use this folder"), isPresented: Binding(
                get: { folders.failure != nil }, set: { if !$0 { folders.failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(folders.failure ?? "")
            }
            if folders.documentsDeclined, folders.root == nil {
                HStack {
                    Text("Access to Documents was declined, so your dictionary stays in Murmeli's own folder.")
                        .font(.look(.help)).foregroundStyle(.look(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                .uiProbe("general.documentsDeclined")
            }
            if let report = folders.report {
                Text(Self.describe(report))
                    .font(.look(.help)).foregroundStyle(.look(report.notMoved.isEmpty ? .textSecondary : .danger))
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("general.moveReport")
            }
            Toggle("Sync settings through this folder", isOn: Binding(
                get: { settings.syncSettings && sync.folder != nil },
                set: { settings.syncSettings = $0 }))
                .disabled(sync.folder == nil)
                .uiProbe("general.sync")
                .settingsItem(.syncSettings)
            if sync.folder == nil {
                Text("Move into the Murmeli folder first.")
                    .font(.look(.help)).foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            } else if settings.syncSettings, sync.isWaiting {
                Label("The folder can't be reached or isn't downloaded yet. Changes are kept on this Mac and sync once it is back.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Murmeli folder")
        } footer: {
            Text("Your dictionary, voice notes and synced settings are in this folder, each in its own folder. Settings sync between Macs only when the folder is kept in step, by iCloud Drive or another sync tool. With sync on: your spoken languages, the behavior and rewriting settings with their app and website rules, the voice note style, the translation language, the read-aloud voices and speed, how long dictations are kept and the app language (after a restart). Shortcuts and the microphone stay on each Mac. The history, statistics and models stay in Murmeli's own folder.")
                .settingsFootnote()
        }
    }

    /// The question before a move names what moves and warns about the other Macs (owner's decision).
    static func question(root: URL, notes: Int) -> String {
        String(localized: "Your dictionary is copied to \(DictionaryPane.displayPath(of: root)), and your voice notes (\(notes)) and this Mac's synced settings are moved there. Every Mac that shares these folders needs this version of Murmeli first, or it keeps using the old files.")
    }

    static func describe(_ report: MurmeliFolderModel.Report) -> String {
        var text = String(localized: "Moved \(report.notesMoved) notes.")
        if report.usedExistingDictionary {
            text += " " + String(localized: "The folder already had a dictionary, which Murmeli uses now.")
        }
        if !report.notMoved.isEmpty {
            text += " " + String(localized: "Not moved, still in the old folder: \(report.notMoved.joined(separator: ", ")).")
        }
        return text
    }

    private func ask(_ root: URL) {
        Task { asking = (root, await folders.notesToMove()) }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folders.root ?? MurmeliFolder.defaultRoot.deletingLastPathComponent()
        panel.prompt = String(localized: "Use this folder")
        panel.message = String(localized: "Murmeli keeps your dictionary, voice notes and synced settings in this folder.")
        guard panel.runModal() == .OK, let root = panel.url else { return }
        if let current = folders.root, MurmeliFolder.sameFolder(current, root) { return }
        ask(root)
    }
}

