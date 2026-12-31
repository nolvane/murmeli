import AppKit
import MurmeliKit
import SwiftUI

/// Permissions, behaviour and the app's own language.
struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: Permissions
    /// The speaker model's state for the Meetings section (#311, D-164).
    let speakers: SpeakerSeparator
    /// Settings sync between Macs (#121, D-80); nil where a picture or check leaves it out.
    var sync: SettingsSyncer?

    var body: some View {
        SettingsPane {
            // The Murmeli folder first (#200, AC1).
            if let sync {
                SyncSection(settings: settings, sync: sync, dictionaryStore: sync.dictionaryStoreForView, folders: sync.folders)
            }

            permissionsSection

            Section {
                Toggle(isOn: $settings.removeDisfluencies) {
                    DetailLabel(title: "Remove filler words and self-corrections",
                                detail: "\u{201C}At 3, no, at 4\u{201D} becomes \u{201C}at 4\u{201D}.", help: .fillers)
                }
                .settingsItem(.removeFillers)
                Toggle("Add a space when continuing a sentence", isOn: $settings.smartSpacing)
                    .settingsItem(.smartSpacing)
                Toggle("Capitalize the start of a sentence", isOn: $settings.capitalizeSentenceStart)
                    .settingsItem(.capitalize)
            } header: {
                Text("Writing")
            }

            Section {
                Toggle(isOn: $settings.livePreview) {
                    DetailLabel(title: "Show live text while speaking", detail: "Your words appear next to the pill as you speak.")
                }
                .settingsItem(.liveText)
                // Where the pill shows (#263, D-136); dragging the pill chooses it too.
                LabeledContent {
                    LookPopUp(String(localized: "Pill position"), selection: $settings.pillPlace, groups: [[
                        .init(String(localized: "Bottom"), PillPlace.bottom),
                        .init(String(localized: "Top"), PillPlace.top),
                        .init(String(localized: "Left"), PillPlace.left),
                        .init(String(localized: "Right"), PillPlace.right),
                    ]])
                } label: {
                    DetailLabel(title: "Pill position", detail: "Or drag the pill to an edge of the screen.")
                }
                .uiProbe("general.pillPlace")
                .settingsItem(.pillPlace)
                Toggle("Play sounds", isOn: $settings.playSounds)
                    .settingsItem(.playSounds)
                Toggle("Restore the clipboard after pasting", isOn: $settings.restoreClipboard)
                    .settingsItem(.restoreClipboard)
            } header: {
                Text("While you dictate")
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
                    LabeledContent {
                        Button("Restart now") { AppRelauncher.relaunch() }
                    } label: {
                        HelpLine("Restart \(AppInfo.name) to use the new language.")
                    }
                }
                // The speed the time saved in Statistics is counted with (#203, D-102; there since D-23).
                LabeledContent {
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
                } label: {
                    DetailLabel(title: "Your typing speed", detail: "Statistics use it to work out the time you saved.")
                }
                .settingsItem(.typingSpeed)
                OpenAtLoginRows()
                    .settingsItem(.openAtLogin)
            } header: {
                Text("App")
            }

            Section {
                // A call noticed in another app offers the meeting reminder (#226, D-119, D-163); macOS 14.2 tells the apps apart.
                if MeetingController.canNoticeCalls {
                    Toggle(isOn: $settings.offerMeetings) {
                        DetailLabel(title: "Offer to record when a call starts",
                                    detail: "The reminder appears in meeting apps, and in other apps while a camera is on. Nothing records until you start it.",
                                    beta: true, betaName: "offerMeetings")
                    }
                    .uiProbe("general.offerMeetings")
                    .settingsItem(.offerMeetings)
                }
                // The meeting stops by itself when its call ends, and asks when that isn't sure (#264, D-135).
                Toggle(isOn: $settings.stopMeetingsAtCallEnd) {
                    DetailLabel(title: "Stop recording when the call ends",
                                detail: "When the call's app leaves the call. If Murmeli isn't sure, it asks first.",
                                beta: true, betaName: "stopMeetings")
                }
                .uiProbe("general.stopMeetings")
                .settingsItem(.stopMeetings)
                if SpeakerSeparator.isSupported {
                    MeetingSpeakersToggle(settings: settings, separator: speakers)
                        .settingsItem(.meetingSpeakers)
                }
            } header: {
                Text("Meetings")
            }
        }
        .onAppear {
            permissions.refresh()
        }
    }

    /// The speaker switch: turning it on downloads the speaker model when it isn't there; its caption says so first.
    static func turnSpeakers(on: Bool, settings: AppSettings, separator: SpeakerSeparator) {
        settings.meetingSpeakers = on
        if on { Task { try? await separator.prepare() } }
    }

    private var permissionsSection: some View {
        Section {
            MicrophonePermissionRow(permissions: permissions, isMain: true)
                .settingsItem(.microphone)
            AccessibilityPermissionRow(permissions: permissions, isMain: permissions.microphone == .authorized)
                .settingsItem(.accessibility)
        } header: {
            Text("Permissions")
        }
    }
}

/// "Open at login" and, when macOS refused the change, why. Only your click changes the login item: showing what macOS has
/// afterwards is no second change, so the reason stays until the next try (#286).
struct OpenAtLoginRows: View {
    @State private var isOn = LaunchAtLogin.isEnabled
    @State private var error: String?

    var body: some View {
        Group {
            Toggle("Open at login", isOn: Binding(get: { isOn }, set: { change(to: $0) }))
                .uiProbeFrame("general.openAtLogin", item: "")
                .uiProbeValue("general.openAtLogin", value: "\(isOn ? "on" : "off"), \(error == nil ? "no error" : "error")")
            if let error {
                Text(error).font(.look(.help)).foregroundStyle(.look(.danger))
            }
        }
        .onAppear { isOn = LaunchAtLogin.isEnabled }
    }

    private func change(to enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            error = nil
        } catch {
            self.error = String(localized: "Could not change this: \(error.localizedDescription)")
        }
        isOn = LaunchAtLogin.isEnabled
    }
}

/// Settings → General → Murmeli folder (#200, D-107): one folder for the dictionary, the voice notes and the synced
/// settings, and the switch that syncs settings through it. Before one is chosen, where the files are now and the move.
struct SyncSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var sync: SettingsSyncer
    @ObservedObject var dictionaryStore: DictionaryStore
    @ObservedObject var folders: MurmeliFolderModel

    /// The folder a move, Change… or the default folder asks about, with the number of notes it takes along and whether
    /// the folder already has a dictionary.
    @State private var asking: (root: URL, notes: Int, existingDictionary: Bool)?

    var body: some View {
        Section {
            LabeledContent {
                if folders.root != nil {
                    Button("Change…") { choose() }
                        .disabled(folders.isMoving)
                        .uiProbe("general.chooseFolder")
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Folder")
                    if let root = folders.root {
                        // The path opens the folder in Finder, as the folder under a note does.
                        Button { NSWorkspace.shared.activateFileViewerSelecting([root]) } label: {
                            Text(verbatim: DictionaryPane.displayPath(of: root)).lineLimit(1).truncationMode(.middle)
                        }
                        .buttonStyle(.look(.link))
                        .disabled(!folders.isReachable)
                        // The whole path, which the row cuts in the middle.
                        .help(Text(verbatim: root.path))
                        .accessibilityHint(Text("Show in Finder"))
                    } else {
                        Text("None yet").font(.look(.help)).foregroundStyle(.look(.textSecondary))
                    }
                }
            }
            .uiProbe("general.murmeliFolder")
            .settingsItem(.murmeliFolder)
            // On one row that is always there, not the section, whose modifiers would go to each of its rows.
            .alert(String(localized: "Move into the Murmeli folder?"), isPresented: Binding(
                get: { asking != nil }, set: { if !$0 { asking = nil } }
            ), presenting: asking) { asked in
                Button("Move") { Task { await folders.use(asked.root) } }
                Button("Cancel", role: .cancel) {}
            } message: { asked in
                Text(Self.question(root: asked.root, notes: asked.notes, existingDictionary: asked.existingDictionary))
            }
            .alert(String(localized: "Could not use this folder"), isPresented: Binding(
                get: { folders.failure != nil }, set: { if !$0 { folders.failure = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(folders.failure ?? "")
            }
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
            // Only while there is something to do or to wait for: an empty row would still get its height and lines.
            if folders.root == nil || folders.offersDefault || folders.isMoving {
                HStack(spacing: DesignScale.s) {
                    if folders.root == nil {
                        Button("Move into the Murmeli folder…") { ask(folders.proposedRoot) }
                            .uiProbe("general.move")
                        Button("Choose folder…") { choose() }
                    } else if folders.offersDefault {
                        // Back to Documents/Murmeli (#233), with the same question as a move.
                        Button("Use the default folder…") { ask(folders.defaultRoot) }
                            .help(Text(verbatim: DictionaryPane.displayPath(of: folders.defaultRoot)))
                            .uiProbe("general.useDefault")
                            .uiProbeFrame("general.useDefault", item: "button")
                            .background(EnabledProbe(mark: "general.useDefault.enabled"))
                    }
                    if folders.isMoving { ProgressView().controlSize(.small) }
                    Spacer(minLength: 0)
                }
                .disabled(folders.isMoving)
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
            Toggle(isOn: Binding(
                get: { settings.syncSettings && sync.folder != nil },
                set: { settings.syncSettings = $0 })) {
                DetailLabel(title: "Sync settings through this folder",
                            detail: sync.folder == nil ? "Move into the Murmeli folder first."
                                : "Between Macs that share it, for example in iCloud Drive.")
            }
                .disabled(sync.folder == nil)
                .uiProbe("general.sync")
                .settingsItem(.syncSettings)
            if settings.syncSettings, sync.folder != nil, sync.isWaiting {
                Label("The folder can't be reached or isn't downloaded yet. Changes are kept on this Mac and sync once it is back.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            HeadingWithHelp("Murmeli folder", .murmeliFolder)
        }
    }

    /// The question before a move names what moves and warns about the other Macs (owner's decision); a folder that
    /// already has a dictionary keeps it, and the one in use stays where it is (D-25, #233).
    static func question(root: URL, notes: Int, existingDictionary: Bool = false) -> String {
        let place = DictionaryPane.displayPath(of: root)
        let dictionary = existingDictionary
            ? String(localized: "That folder already has a dictionary: Murmeli uses it, and yours stays where it is.")
            : String(localized: "Your dictionary is copied there.")
        return [String(localized: "Your voice notes (\(notes)) and this Mac's synced settings are moved to \(place)."),
                String(localized: "Other files in your notes folder stay where they are."), dictionary,
                String(localized: "Every Mac that shares these folders needs this version of Murmeli first, or it keeps using the old files.")]
            .joined(separator: " ")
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
        Task {
            let asked = (root: root, notes: await folders.notesToMove(), existingDictionary: await folders.hasDictionary(in: root))
            guard let answer = folders.answer else { return asking = asked }
            if answer(Self.question(root: root, notes: asked.notes, existingDictionary: asked.existingDictionary)) {
                await folders.use(root)
            }
        }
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

/// Telling the others in a meeting apart (#112, part 3, D-83; here since #311, D-164). Its caption names the model's download
/// before it is there, which makes turning it on the confirmation; once the model is there it has none (#225).
private struct MeetingSpeakersToggle: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var separator: SpeakerSeparator

    var body: some View {
        Toggle(isOn: Binding(get: { settings.meetingSpeakers }, set: {
            GeneralPane.turnSpeakers(on: $0, settings: settings, separator: separator)
        })) {
            DetailLabel(title: "Tell the other speakers apart", detail: caption, beta: true, betaName: "meetingSpeakers")
        }
        .uiProbe("general.meetingSpeakers")
    }

    private var caption: LocalizedStringKey? {
        switch separator.state {
        case .notDownloaded:
            "Downloads a speaker model once (about 35 MB). After the meeting, the others are labeled Speaker 1, Speaker 2 and so on."
        case .downloading: "Downloading the speaker model…"
        case .ready: nil
        case .failed: "The speaker model could not be downloaded. Murmeli tries again with the next meeting."
        }
    }
}
