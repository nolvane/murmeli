import AppKit
import MurmeliKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var dictionaryStore: DictionaryStore
    @ObservedObject var permissions: Permissions
    @ObservedObject var hotkeys: HotkeyManager

    @State private var microphones: [AudioInputDevice] = []
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            header

            if !permissions.allGranted {
                permissionsSection
            }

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
                Text("Esc cancels while you dictate. Single modifier keys such as right ⌥ or fn need Accessibility access. If fn opens the emoji picker, set System Settings > Keyboard > \u{201C}Press 🌐 key to\u{201D} to \u{201C}Do Nothing\u{201D}.")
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

            Section("Behaviour") {
                Toggle("Show live text while speaking", isOn: $settings.livePreview)
                Toggle("Add a space when continuing a sentence", isOn: $settings.smartSpacing)
                Toggle("Restore the clipboard after pasting", isOn: $settings.restoreClipboard)
                Toggle("Play sounds", isOn: $settings.playSounds)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
            }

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
            Text("Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline.")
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
                Text("\(Int(fraction * 100)) %").monospacedDigit()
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
        case .off: return "Add words to turn it on"
        case .loading: return "Preparing…"
        case .active(let count): return "On for \(count) \(count == 1 ? "word" : "words")"
        case .failed: return "Unavailable, replacements still work"
        }
    }

    private func shortcutLabel(_ title: String, detail: String, role: HotkeyManager.Role) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            if hotkeys.unavailable.contains(role) {
                Text("Used by another app, pick a different one").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func permissionRow(_ title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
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
            launchError = "Could not change this: \(error.localizedDescription)"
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
