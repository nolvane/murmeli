import MurmeliKit
import SwiftUI

/// Long-term statistics: words per period, a heatmap of the last year, and the typing speed and reset
/// that belong to them (D-23).
struct StatisticsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var stats: StatsStore

    @State private var period: StatsPeriod = .week
    @State private var confirmingStatsReset = false

    var body: some View {
        SettingsPane {
            if stats.stats.totalWords == 0 {
                Section {
                    Text("Your statistics appear here after your first dictation.")
                        .settingsFootnote()
                }
            } else {
                wordsSection
                activitySection
            }
            settingsSection
        }
    }

    // MARK: - Words per period

    private var shownPeriod: StatsPeriod {
        stats.stats.availablePeriods().contains(period) ? period : .week
    }

    private var wordsSection: some View {
        Section("Words dictated") {
            VStack(alignment: .leading, spacing: 10) {
                // Bound to the period shown, so a choice that is gone (all time after a reset) never
                // leaves the picker without a selection.
                Picker("Period", selection: Binding(get: { shownPeriod }, set: { period = $0 })) {
                    ForEach(stats.stats.availablePeriods(), id: \.self) { period in
                        Text(Self.title(of: period)).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                HStack(alignment: .firstTextBaseline) {
                    Text("\(stats.stats.words(in: shownPeriod)) words")
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    Spacer()
                    if let start = stats.stats.dataStart(for: shownPeriod) {
                        Text("Since \(start.formatted(date: .long, time: .omitted))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private static func title(of period: StatsPeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "7 days"
        case .month: return "30 days"
        case .quarter: return "3 months"
        case .halfYear: return "6 months"
        case .year: return "1 year"
        case .allTime: return "All time"
        }
    }

    // MARK: - Heatmap

    private var activitySection: some View {
        Section("Activity") {
            HeatmapView(heatmap: StatsHeatmap(stats: stats.stats))
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Settings

    private var settingsSection: some View {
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
        } footer: {
            Text("Time saved in the menu bar menu compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                .settingsFootnote()
        }
        .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
            Button("Reset", role: .destructive) { stats.reset() }
        } message: {
            Text("All counts start again from zero.")
        }
    }
}

/// One square per day, a column per week, with month names above and a legend below.
private struct HeatmapView: View {
    let heatmap: StatsHeatmap

    static let cell: CGFloat = 7
    static let gap: CGFloat = 2
    private static var step: CGFloat { cell + gap }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            monthLabels
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(heatmap.columns.indices, id: \.self) { index in
                    VStack(spacing: Self.gap) {
                        ForEach(0..<7, id: \.self) { row in
                            if let day = heatmap.columns[index][row] {
                                square(level: day.level)
                                    .help(Self.description(of: day))
                                    .accessibilityElement()
                                    .accessibilityLabel(Self.description(of: day))
                            } else {
                                Color.clear.frame(width: Self.cell, height: Self.cell)
                            }
                        }
                    }
                }
            }
            legend
        }
        .fixedSize()
    }

    /// Month names over the week that holds each month's first day, leaving out one that would run into
    /// the one before or past the last week.
    private var monthLabels: some View {
        let shown = heatmap.months.reduce(into: [StatsHeatmap.MonthLabel]()) { shown, month in
            if let last = shown.last, month.column - last.column < 3 { return }
            if heatmap.columns.count - month.column < 3 { return }
            shown.append(month)
        }
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: CGFloat(heatmap.columns.count) * Self.step - Self.gap, height: 12)
            ForEach(shown, id: \.column) { month in
                Text(month.date.formatted(.dateTime.month(.abbreviated)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: CGFloat(month.column) * Self.step)
            }
        }
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack(spacing: Self.gap) {
            Spacer()
            Text("Less").padding(.trailing, 2)
            ForEach(0...StatsHeatmap.levels, id: \.self) { square(level: $0) }
            Text("More").padding(.leading, 2)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func square(level: Int) -> some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(level == 0 ? Color.primary.opacity(0.08)
                             : Color.accentColor.opacity(0.25 + 0.75 * Double(level - 1) / Double(StatsHeatmap.levels - 1)))
            .frame(width: Self.cell, height: Self.cell)
    }

    private static func description(of day: StatsHeatmap.Day) -> String {
        // The count as its own string keeps its plural forms; the pair only sets the punctuation.
        let words = String(localized: "\(day.words) words")
        return String(localized: "\(day.date.formatted(date: .long, time: .omitted)): \(words)",
                      comment: "A day in the statistics heatmap: its date and how many words were dictated")
    }
}
