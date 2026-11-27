import AppKit
import SwiftUI

/// The app, its version and the credits.
struct AboutPane: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            VStack(spacing: 4) {
                Text(AppInfo.name).font(.title.weight(.semibold))
                Text("Private dictation that runs entirely on this Mac")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("Version \(AppInfo.version)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
            Link("Source code", destination: AppInfo.repositoryURL)
            Text("Speech model: Parakeet Ultra by moondream, based on NVIDIA Parakeet TDT 0.6B v3, CC BY 4.0. Runs with FluidAudio (Apache 2.0).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 32)
        .frame(width: SettingsPane<EmptyView>.width)
    }
}
