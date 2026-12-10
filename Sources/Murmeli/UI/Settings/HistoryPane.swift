import MurmeliKit
import SwiftUI

/// How long dictations are kept.
struct HistoryPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var history: HistoryStore
    let openHistory: () -> Void
    /// "Export history…" (#113, D-55); replaced in `demo check`.
    var export: @MainActor ([DictationHistory.Entry]) -> Void = { HistoryExporter.export($0) }

    @State private var confirmingHistoryClear = false

    var body: some View {
        SettingsPane {
            Section {
                Picker("Keep dictations", selection: $settings.historyRetention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { retention in
                        Text(verbatim: retention.label).tag(retention)
                    }
                }
                HStack {
                    Button("Show history", action: openHistory)
                    Spacer()
                    Button("Export history…") { export(history.history.entries) }
                        .disabled(history.history.entries.isEmpty)
                        .uiProbe(HistoryView.exportIdentifier, item: history.history.entries.isEmpty ? "disabled" : "enabled")
                    Button("Clear history…") { confirmingHistoryClear = true }
                        .disabled(history.history.entries.isEmpty)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Your recent dictations, to copy them again from the menu bar menu. They are stored only on this Mac and left out of backups. A shorter time deletes older dictations right away.")
                    .settingsFootnote()
            }
            .confirmationDialog("Clear the history?", isPresented: $confirmingHistoryClear) {
                Button("Clear history", role: .destructive) { history.clear() }
            } message: {
                Text("All saved dictations are deleted from this Mac.")
            }
        }
    }
}
