import MurmeliKit
import SwiftUI

/// Where the speech model stands: loading, downloading with its progress, optimising, ready, or failed with
/// Retry. Shared by Settings → Languages and the setup assistant (#125, D-51).
struct ModelStatusView: View {
    @ObservedObject var engine: TranscriptionEngine

    var body: some View {
        switch engine.state {
        case .idle, .loading:
            HStack(spacing: DesignScale.s) { ProgressView().controlSize(.small); Text("Loading") }
                .uiProbe("model.status", item: "loading")
        case .downloading(let fraction):
            HStack(spacing: DesignScale.s) {
                ProgressView(value: fraction).frame(width: 120)
                Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            }
            .uiProbe("model.status", item: "downloading")
        case .compiling:
            HStack(spacing: DesignScale.s) { ProgressView().controlSize(.small); Text("Optimizing for this Mac") }
                .uiProbe("model.status", item: "compiling")
        case .ready where !engine.modelOnDisk:
            // Still loaded, so dictation works until Murmeli quits; the next start downloads it again (#83).
            Label("Files deleted, downloaded again at the next start", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.look(.textSecondary))
                .uiProbe("languages.filesDeleted")
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.look(.stateOk))
                .uiProbe("model.status", item: "ready")
        case .failed(let message):
            VStack(alignment: .trailing, spacing: DesignScale.xs) {
                Text(message).font(.look(.help)).foregroundStyle(.look(.danger)).multilineTextAlignment(.trailing)
                Button("Retry") { Task { await engine.prepare() } }
            }
            .uiProbe("model.status", item: "failed")
        }
    }
}
