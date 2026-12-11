import AppKit
import MurmeliKit
import SwiftUI

/// Permissions, behaviour and the app's own language.
struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: Permissions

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
                Toggle("Show live text while speaking", isOn: $settings.livePreview)
                Toggle("Add a space when continuing a sentence", isOn: $settings.smartSpacing)
                Toggle("Capitalize the start of a sentence", isOn: $settings.capitalizeSentenceStart)
                Toggle("Restore the clipboard after pasting", isOn: $settings.restoreClipboard)
                Toggle("Play sounds", isOn: $settings.playSounds)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let launchError {
                    Text(launchError).font(.callout).foregroundStyle(.red)
                }
            } header: {
                Text("Behaviour")
            } footer: {
                Text("Filler words are sounds like \u{201C}ähm\u{201D} or \u{201C}uh\u{201D}, an English \u{201C}like\u{201D} or \u{201C}you know\u{201D} between commas, a \u{201C}So,\u{201D} at the start of a sentence and a small word said twice (\u{201C}the the\u{201D}). When you correct yourself (\u{201C}at 3, no, at 4\u{201D}), only the correction is written. Say \u{201C}new paragraph\u{201D} or \u{201C}new line\u{201D} on its own for a break, and \u{201C}comma\u{201D}, \u{201C}period\u{201D}, \u{201C}question mark\u{201D}, \u{201C}exclamation mark\u{201D} or \u{201C}colon\u{201D} on its own for the sign. For a list, say \u{201C}numbered list\u{201D}, then \u{201C}first\u{201D}, \u{201C}second\u{201D} and so on before each item.")
                    .settingsFootnote()
            }

            Section {
                Picker("App language", selection: $settings.appLanguage) {
                    Text("Same as macOS").tag(String?.none)
                    ForEach(AppSettings.languages) { language in
                        Text(verbatim: language.name).tag(String?.some(language.code))
                    }
                }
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
            AccessibilityPermissionRow(permissions: permissions)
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
