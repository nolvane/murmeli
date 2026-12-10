import MurmeliKit
import SwiftUI

/// Long-term statistics: since when Murmeli is used with the current and longest run of days (#67), words,
/// time saved, speed and active days per period (D-34), a heatmap of the last year, and the typing speed and
/// reset that belong to them (D-23). Shown as the main window's Statistics section (#118, D-54).
struct StatisticsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var stats: StatsStore
    /// A day shown as if the pointer were on it, for the previews.
    var previewHoveredDay: Date?
    /// Off only for the previews, which picture the whole pane at its own height.
    var fillsWindow = true

    @State private var period: StatsPeriod = .week
    @State private var confirmingStatsReset = false

    var body: some View {
        SettingsPane(fillsWindow: fillsWindow) {
            if stats.stats.totalWords == 0 {
                Section {
                    Text("Your statistics appear here after your first dictation.")
                        .settingsFootnote()
                }
            } else {
                journeySection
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
        Section("Overview") {
            VStack(alignment: .leading, spacing: 12) {
                // Bound to the period shown, so a choice that is gone (all time after a reset) never
                // leaves the picker without a selection.
                Picker("Period", selection: Binding(get: { shownPeriod }, set: { period = $0 })) {
                    ForEach(stats.stats.availablePeriods(), id: \.self) { period in
                        Text(Self.title(of: period)).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                figures
            }
        }
    }

    // MARK: - Since when (#67)

    /// The day number with Murmeli and since when, then the current and the longest run of days with
    /// dictation. Calm on purpose: no animation or colour, whatever the values.
    private var journeySection: some View {
        let data = stats.stats
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                if let day = data.daysUsingMurmeli(), let first = data.firstDay() {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Day \(day) with Murmeli")
                            .font(.title3.weight(.semibold))
                        Text("Since \(first.formatted(date: .long, time: .omitted))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .uiProbe("stats.journey")
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow {
                        figure(data.streakDays().formatted(), label: "Days in a row")
                        figure(data.longestStreakDays().formatted(), label: "Longest run")
                    }
                }
            }
        }
    }

    /// Four figures of the chosen period, in two rows like the menu bar menu (D-34).
    private var figures: some View {
        let data = stats.stats
        let period = shownPeriod
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
            GridRow {
                figure(data.words(in: period).formatted(), label: "Words dictated")
                figure(StatsMenuView.duration(data.timeSavedSeconds(in: period,
                                                                    typingWordsPerMinute: settings.typingWordsPerMinute)),
                       label: "Time saved")
            }
            GridRow {
                figure(data.wordsPerMinute(in: period).map { $0.formatted() } ?? "…", label: "Words per minute")
                figure(data.activeDays(in: period).formatted(), label: "Days with dictation")
            }
        }
    }

    private func figure(_ value: String, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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
            HeatmapView(heatmap: StatsHeatmap(stats: stats.stats), previewHoveredDay: previewHoveredDay)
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
            Text("Time saved compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                .settingsFootnote()
        }
        .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
            Button("Reset", role: .destructive) { stats.reset() }
        } message: {
            Text("Everything starts again from zero: words dictated, time saved, words per minute, days with dictation, the activity, days in a row, the longest run and the days with Murmeli, which start again at day 1 with your next dictation, and how often each dictionary entry was used. Your typing speed stays as it is.")
        }
    }
}

/// One square per day, a column per week, with month names above, and below the legend and the day the
/// pointer is on, shown at once (#35).
private struct HeatmapView: View {
    let heatmap: StatsHeatmap
    var previewHoveredDay: Date?

    /// The date under the pointer; the day itself is looked up in the current heatmap, so a dictation
    /// while pointing updates the line.
    @State private var hoveredDate: Date?

    static let cell: CGFloat = 7
    static let gap: CGFloat = 2
    private static var step: CGFloat { cell + gap }
    private var gridWidth: CGFloat { CGFloat(heatmap.columns.count) * Self.step - Self.gap }

    private var shownDay: StatsHeatmap.Day? {
        guard let date = hoveredDate ?? previewHoveredDay else { return nil }
        return heatmap.columns.flatMap { $0 }.compactMap { $0 }
            .first { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            monthLabels
            grid
            footer
        }
        .fixedSize()
    }

    private var grid: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(heatmap.columns.indices, id: \.self) { index in
                VStack(spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        if let day = heatmap.columns[index][row] {
                            square(level: day.level, outlined: day.date == shownDay?.date)
                                .accessibilityElement()
                                .accessibilityLabel(Self.description(of: day))
                        } else {
                            Color.clear.frame(width: Self.cell, height: Self.cell)
                        }
                    }
                }
            }
        }
        // One hover area over the whole grid, gaps included, so moving from square to square never
        // clears the line in between.
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): hoveredDate = day(at: location)?.date
            case .ended: hoveredDate = nil
            }
        }
    }

    private func day(at location: CGPoint) -> StatsHeatmap.Day? {
        guard !heatmap.columns.isEmpty else { return nil }
        let column = min(max(Int(location.x / Self.step), 0), heatmap.columns.count - 1)
        let row = min(max(Int(location.y / Self.step), 0), 6)
        return heatmap.columns[column][row]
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
            Color.clear.frame(width: gridWidth, height: 12)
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

    /// The hovered day on the left, the legend on the right, as wide as the grid and one line high
    /// whether or not a day is hovered.
    private var footer: some View {
        HStack(spacing: 8) {
            Text(verbatim: shownDay.map(Self.description(of:)) ?? " ")
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            legend.fixedSize()
        }
        .font(.caption2)
        .frame(width: gridWidth)
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack(spacing: Self.gap) {
            Text("Less").padding(.trailing, 2)
            ForEach(0...StatsHeatmap.levels, id: \.self) { square(level: $0) }
            Text("More").padding(.leading, 2)
        }
        .foregroundStyle(.secondary)
    }

    private func square(level: Int, outlined: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(level == 0 ? Color.primary.opacity(0.08)
                             : Color.accentColor.opacity(0.25 + 0.75 * Double(level - 1) / Double(StatsHeatmap.levels - 1)))
            .overlay {
                if outlined {
                    RoundedRectangle(cornerRadius: 2).stroke(Color.primary.opacity(0.85), lineWidth: 1).padding(-1)
                }
            }
            .frame(width: Self.cell, height: Self.cell)
    }

    private static func description(of day: StatsHeatmap.Day) -> String {
        // Each count as its own string keeps its plural forms; the pattern only sets the punctuation.
        let date = day.date.formatted(date: .long, time: .omitted)
        let words = String(localized: "\(day.words) words")
        guard let dictations = day.dictations, day.words > 0 else {
            return String(localized: "\(date): \(words)",
                          comment: "A day in the statistics heatmap: its date and how many words were dictated")
        }
        let count = String(localized: "\(dictations) dictations")
        return String(localized: "\(date): \(words), \(count)",
                      comment: "A day in the statistics heatmap: its date, how many words and how many dictations")
    }
}
