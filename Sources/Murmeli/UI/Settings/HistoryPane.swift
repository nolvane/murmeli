import MurmeliKit
import SwiftUI

/// How long dictations are kept, and the statistics.
struct HistoryPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var history: HistoryStore
    @ObservedObject var stats: StatsStore
    let openHistory: () -> Void

    @State private var confirmingHistoryClear = false
    @State private var confirmingStatsReset = false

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

            Section {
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
                HStack {
                    Spacer()
                    Button("Reset statistics…") { confirmingStatsReset = true }
                        .disabled(stats.stats.totalWords == 0)
                }
            } header: {
                Text("Statistics")
            } footer: {
                Text("The statistics are in the menu bar menu. Time saved compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                    .settingsFootnote()
            }
            .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
                Button("Reset", role: .destructive) { stats.reset() }
            } message: {
                Text("All counts start again from zero.")
            }
        }
    }
}
