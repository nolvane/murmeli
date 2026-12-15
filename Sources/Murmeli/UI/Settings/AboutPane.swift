import AppKit
import MurmeliKit
import SwiftUI

/// The app, its version, updates, help and the credits, as rows (#215, D-111).
struct AboutPane: View {
    @ObservedObject var updater: Updater
    /// Opens the setup assistant's tutorial again (#125, D-51).
    var showTutorial: () -> Void

    var body: some View {
        SettingsPane {
            Section {
                VStack(spacing: DesignScale.xs) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 88, height: 88)
                        .accessibilityHidden(true)
                        .padding(.bottom, DesignScale.s)
                    Text(AppInfo.name).font(.system(size: DesignScale.appName, weight: .semibold))
                    Text("Private dictation that runs entirely on this Mac")
                        .foregroundStyle(.look(.textSecondary))
                        .multilineTextAlignment(.center)
                    Text("Version \(AppInfo.version)")
                        .font(.look(.help))
                        .foregroundStyle(.look(.textSecondary))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
            }

            // Release builds only; a build from source does not update itself.
            if updater.isAvailable {
                Section {
                    Toggle(isOn: Binding(get: { updater.checksAutomatically }, set: { updater.checksAutomatically = $0 })) {
                        DetailLabel(title: "Check automatically",
                                    detail: "Once a day, at GitHub, which sees your IP address and your version, nothing else.")
                    }
                    .settingsItem(.updateCheck)
                    updateRow
                        .uiProbe("about.updates")
                } header: {
                    Text("Updates")
                }
            }

            Section {
                LabeledContent {
                    Button("Show tutorial", action: showTutorial)
                        .uiProbe("about.tutorial")
                } label: {
                    DetailLabel(title: "Tutorial", detail: "Shortcuts and permissions, step by step.")
                }
                .settingsItem(.tutorial)
                LabeledContent("How Murmeli works") {
                    Button("Open guide") { NSWorkspace.shared.open(AppInfo.howItWorksURL) }
                }
                LabeledContent {
                    Button("Open") { NSWorkspace.shared.open(AppInfo.repositoryURL) }
                        .accessibilityLabel(Text("Open the source code"))
                } label: {
                    DetailLabel(title: "Source code", detail: "Open source, on GitHub.")
                }
            } header: {
                Text("Help")
            }

            Section {
                // In full, however long: the licenses ask for it.
                Text("Speech model: Parakeet Ultra by moondream, based on NVIDIA Parakeet TDT 0.6B v3, CC BY 4.0. Runs with FluidAudio (Apache 2.0).")
                    .font(.look(.help))
                    .foregroundStyle(.look(.textSecondary))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Licenses")
            }
        }
    }

    /// What the last check said, with the button for the next step.
    @ViewBuilder private var updateRow: some View {
        LabeledContent {
            if updater.newVersion != nil {
                Button("Update…") { updater.checkForUpdates() }
                    .buttonStyle(.look(.main))
                    .disabled(!updater.canCheck)
            } else {
                Button("Check now") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let version = updater.newVersion {
                    Text("Murmeli \(version) is available")
                } else if updater.outcome == .failed {
                    Text("Check for updates")
                    HelpLine("Couldn't check. Try again when you're online.", isError: true)
                } else {
                    if updater.outcome == .upToDate { Text("Murmeli is up to date") } else { Text("Check for updates") }
                    if let date = updater.lastCheck {
                        HelpLine("Last checked: \(Self.describe(date))")
                    } else {
                        HelpLine("Not checked yet.")
                    }
                }
            }
        }
    }

    /// "today at 08:12" in the app's language.
    private static func describe(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        formatter.formattingContext = .middleOfSentence
        return formatter.string(from: date)
    }
}
