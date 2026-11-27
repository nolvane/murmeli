import MurmeliKit
import SwiftUI

/// How long dictations are kept.
struct HistoryPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var history: HistoryStore
    let openHistory: () -> Void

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
