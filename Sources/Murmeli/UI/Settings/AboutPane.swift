import AppKit
import MurmeliKit
import SwiftUI

/// The app, its version, updates and the credits.
struct AboutPane: View {
    @ObservedObject var updater: Updater
    /// Opens the setup assistant's tutorial again (#125, D-51).
    var showTutorial: () -> Void

    var body: some View {
        VStack(spacing: DesignScale.l) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            VStack(spacing: DesignScale.xs) {
                Text(AppInfo.name).font(.title.weight(.semibold))
                Text("Private dictation that runs entirely on this Mac")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("Version \(AppInfo.version)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            // Release builds only; a build from source does not update itself.
            if updater.isAvailable {
                updates
            }
            HStack(spacing: DesignScale.l) {
                Button("Show tutorial", action: showTutorial)
                    .buttonStyle(.link)
                    .uiProbe("about.tutorial")
                    .settingsItem(.tutorial)
                Link("How Murmeli works", destination: AppInfo.howItWorksURL)
                Link("Source code", destination: AppInfo.repositoryURL)
            }
            Text("Speech model: Parakeet Ultra by moondream, based on NVIDIA Parakeet TDT 0.6B v3, CC BY 4.0. Runs with FluidAudio (Apache 2.0).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, DesignScale.s)
        }
        .padding(.horizontal, DesignScale.xxl)
        .padding(.vertical, DesignScale.xxl)
        .frame(width: SettingsPane<EmptyView>.width)
    }

    private var updates: some View {
        VStack(spacing: DesignScale.s) {
            Button("Check for updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheck)
            Toggle("Check for updates automatically", isOn: Binding(
                get: { updater.checksAutomatically },
                set: { updater.checksAutomatically = $0 }))
                .toggleStyle(.checkbox)
            Text("Once a day, Murmeli asks GitHub whether there is a new version. GitHub sees your IP address and the version you use, nothing else.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, DesignScale.xs)
    }
}
