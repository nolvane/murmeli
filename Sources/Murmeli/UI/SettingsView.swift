import AppKit
import MurmeliKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var dictionaryStore: DictionaryStore
    @ObservedObject var permissions: Permissions
    @ObservedObject var hotkeys: HotkeyManager
    @ObservedObject var stats: StatsStore

    @State private var microphones: [AudioInputDevice] = []
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?
    @State private var confirmingStatsReset = false

    var body: some View {
        Form {
            header

            if !permissions.allGranted {
                permissionsSection
            }

            statsSection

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

            dictionarySection
            modelSection

            Section("Microphone") {
                Picker("Input", selection: $settings.microphoneUID) {
                    Text("System default").tag(String?.none)
                    ForEach(microphones) { device in
                        Text(device.name).tag(String?.some(device.uid))
                    }
                }
            }

            Section {
                Toggle("Remove filler words and self-corrections", isOn: $settings.removeDisfluencies)
                Toggle("Show live text while speaking", isOn: $settings.livePreview)
                Toggle("Add a space when continuing a sentence", isOn: $settings.smartSpacing)
                Toggle("Restore the clipboard after pasting", isOn: $settings.restoreClipboard)
                Toggle("Play sounds", isOn: $settings.playSounds)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Behaviour")
            } footer: {
                Text("Filler words are sounds like \u{201C}ähm\u{201D} or \u{201C}uh\u{201D}. When you correct yourself (\u{201C}at 3, no, at 4\u{201D}), only the correction is written.")
                    .settingsFootnote()
            }

            languageSection
            footer
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .frame(minHeight: 560)
        .onAppear {
            microphones = AudioDevices.inputDevices()
            launchAtLogin = LaunchAtLogin.isEnabled
            permissions.refresh()
        }
    }

    // MARK: - Sections

    private var statsSection: some View {
        let numbers = stats.stats
        return Section {
            if numbers.totalWords == 0 {
                Text("Your statistics appear here after your first dictation.")
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    statTile(numbers.totalWords.formatted(), label: "Words dictated")
                    statTile(Self.duration(numbers.timeSavedSeconds(typingWordsPerMinute: settings.typingWordsPerMinute)),
                             label: "Time saved")
                    statTile(numbers.wordsPerMinute.map { $0.formatted() } ?? "…", label: "Words per minute")
                }
                .padding(.vertical, 4)
                LabeledContent("Last 7 days") {
                    Text("\(numbers.wordsInLastWeek()) words")
                }
                LabeledContent("Dictations", value: numbers.totalDictations.formatted())
                LabeledContent("Days in a row") {
                    Text("\(numbers.streakDays()) days")
                }
            }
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
        } header: {
            HStack {
                Text("Statistics")
                Spacer()
                if numbers.totalWords > 0 {
                    Button("Reset…") { confirmingStatsReset = true }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
        } footer: {
            Text("Time saved compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                .settingsFootnote()
        }
        .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
            Button("Reset", role: .destructive) { stats.reset() }
        } message: {
            Text("All counts start again from zero.")
        }
    }

    private func statTile(_ value: String, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "1 hr, 5 min" in the user's language.
    private static func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: seconds.rounded()) ?? ""
    }

    private var languageSection: some View {
        Section("Language") {
            Picker("App language", selection: $settings.appLanguage) {
                Text("Same as macOS").tag(String?.none)
                ForEach(AppSettings.languages) { language in
                    Text(verbatim: language.name).tag(String?.some(language.code))
                }
            }
            if settings.languageNeedsRestart {
                HStack {
                    Text("Restart \(AppInfo.name) to use the new language.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart now") { AppRelauncher.relaunch() }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(AppInfo.name).font(.title2.weight(.semibold))
                Text("Private dictation that runs entirely on this Mac")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var permissionsSection: some View {
        Section {
            permissionRow(
                "Microphone", detail: "To hear you while you dictate",
                granted: permissions.microphone == .authorized,
                action: {
                    if permissions.microphone == .notDetermined {
                        Task { await permissions.requestMicrophone() }
                    } else {
                        permissions.openMicrophoneSettings()
                    }
                })
            permissionRow(
                "Accessibility", detail: "To paste the text and to use single modifier keys",
                granted: permissions.accessibility,
                action: {
                    permissions.requestAccessibility()
                    permissions.openAccessibilitySettings()
                })
        } header: {
            Text("Permissions")
        } footer: {
            Text("Audio never leaves your Mac. After allowing Accessibility, Murmeli picks it up within a few seconds.")
                .settingsFootnote()
        }
    }

    private var dictionarySection: some View {
        Section {
            LabeledContent("Words and names", value: "\(dictionaryStore.dictionary.terms.count)")
            LabeledContent("Replacements", value: "\(dictionaryStore.dictionary.replacements.count)")
            LabeledContent("Word boost") { Text(vocabularyStatus).foregroundStyle(.secondary) }
            HStack {
                Button("Open dictionary") { dictionaryStore.open() }
                Button("Show in Finder") { dictionaryStore.revealInFinder() }
                Spacer()
            }
        } header: {
            Text("Dictionary")
        } footer: {
            Text("A text file with one entry per line. A plain word (Kubernetes) is listened for and spelled exactly that way. A rule like \u{201C}chat gpt -> ChatGPT\u{201D} replaces text. Changes apply as soon as you save.")
                .settingsFootnote()
        }
    }

    private var modelSection: some View {
        Section {
            LabeledContent("Model") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(TranscriptionEngine.modelName)
                    Text(TranscriptionEngine.modelSummary).font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Status") { modelStatus }
            HStack {
                Button("Show model files") {
                    NSWorkspace.shared.activateFileViewerSelecting([TranscriptionEngine.modelDirectory])
                }
                .disabled(!TranscriptionEngine.isModelDownloaded)
                Spacer()
            }
        } header: {
            Text("Speech model")
        } footer: {
            Text("Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline. It recognises the language you speak by itself.")
                .settingsFootnote()
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        switch engine.state {
        case .idle, .loading:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading") }
        case .downloading(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction).frame(width: 120)
                Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            }
        case .compiling:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Optimising for this Mac") }
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            VStack(alignment: .trailing, spacing: 4) {
                Text(message).font(.caption).foregroundStyle(.red).multilineTextAlignment(.trailing)
                Button("Retry") { Task { await engine.prepare() } }
            }
        }
    }

    private var footer: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Version \(AppInfo.version)")
                    Spacer()
                    Link("Source code", destination: AppInfo.repositoryURL)
                }
                Text("Speech model: Parakeet Ultra by moondream, based on NVIDIA Parakeet TDT 0.6B v3, CC BY 4.0. Runs with FluidAudio (Apache 2.0).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Pieces

    private var vocabularyStatus: String {
        switch engine.vocabularyState {
        case .off: return String(localized: "Add words to turn it on")
        case .loading: return String(localized: "Preparing…")
        case .active(let count): return String(localized: "On for \(count) words")
        case .failed: return String(localized: "Unavailable, replacements still work")
        }
    }

    private func shortcutLabel(_ title: LocalizedStringKey, detail: LocalizedStringKey, role: HotkeyManager.Role) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            if hotkeys.unavailable.contains(role) {
                Text("Used by another app, pick a different one").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func permissionRow(
        _ title: LocalizedStringKey, detail: LocalizedStringKey, granted: Bool, action: @escaping () -> Void
    ) -> some View {
        LabeledContent {
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…", action: action).buttonStyle(.borderedProminent)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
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

private extension Text {
    func settingsFootnote() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
