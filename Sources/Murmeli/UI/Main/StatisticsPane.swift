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
                    // On the button, not the section, whose modifiers go to each of its rows.
                    .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
                        Button("Reset", role: .destructive) { stats.reset() }
                    } message: {
                        Text("Everything starts again from zero: words dictated, time saved, words per minute, days with dictation, the activity, days in a row, the longest run and the days with Murmeli, which start again at day 1 with your next dictation, and how often each dictionary entry was used. Your typing speed stays as it is.")
                    }
            }
        } footer: {
            Text("Time saved compares speaking with typing at your typing speed. Only counts are stored, never what you said.")
                .settingsFootnote()
        }
    }
}

/// One square per day, a column per week, with month names above, and below the legend and the day the
/// pointer is on, shown at once (#35).
struct HeatmapView: View {
    let heatmap: StatsHeatmap
    var previewHoveredDay: Date?

    /// The square under the pointer; the day itself is read from the current heatmap, so a dictation while
    /// pointing updates the line. A square, not a date: finding the day is one lookup (#184, D-91).
    @State private var hoveredCell: Cell?

    struct Cell: Equatable {
        let column: Int
        let row: Int
    }

    static let cell: CGFloat = 7
    static let gap: CGFloat = 2
    private static var step: CGFloat { cell + gap }
    private var gridWidth: CGFloat { CGFloat(heatmap.columns.count) * Self.step - Self.gap }

    /// The square shown: the one under the pointer, else the one a preview points at.
    private var shownCell: Cell? {
        if let hoveredCell { return hoveredCell }
        guard let date = previewHoveredDay else { return nil }
        for (column, days) in heatmap.columns.enumerated() {
            if let row = days.firstIndex(where: { $0.map { Calendar.current.isDate($0.date, inSameDayAs: date) } ?? false }) {
                return Cell(column: column, row: row)
            }
        }
        return nil
    }

    private func day(in cell: Cell?) -> StatsHeatmap.Day? {
        guard let cell, heatmap.columns.indices.contains(cell.column) else { return nil }
        return heatmap.columns[cell.column][cell.row]
    }

    var body: some View {
        let cell = shownCell
        VStack(alignment: .leading, spacing: 4) {
            monthLabels
            grid(outlining: day(in: cell) == nil ? nil : cell)
            footer(day(in: cell))
        }
        .fixedSize()
    }

    /// The squares, which don't change while the pointer moves, and one outline over the square pointed at, so a
    /// move redraws the outline and the line only, not 371 squares (#184).
    private func grid(outlining cell: Cell?) -> some View {
        HeatmapSquares(heatmap: heatmap)
            .equatable()
            .overlay(alignment: .topLeading) {
                if let cell {
                    RoundedRectangle(cornerRadius: 2).stroke(Color.primary.opacity(0.85), lineWidth: 1)
                        .frame(width: Self.cell + 2, height: Self.cell + 2)
                        .offset(x: CGFloat(cell.column) * Self.step - 1, y: CGFloat(cell.row) * Self.step - 1)
                        .allowsHitTesting(false)
                }
            }
            // One hover area over the whole grid, gaps included, so moving from square to square never
            // clears the line in between.
            .contentShape(Rectangle())
            .uiProbeFrame("stats.heatmap", item: "grid")
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    let next = Self.cell(at: location, in: heatmap)
                    if next != hoveredCell { hoveredCell = next }
                case .ended:
                    if hoveredCell != nil { hoveredCell = nil }
                }
            }
    }

    static func cell(at location: CGPoint, in heatmap: StatsHeatmap) -> Cell? {
        guard !heatmap.columns.isEmpty else { return nil }
        let column = min(max(Int(location.x / step), 0), heatmap.columns.count - 1)
        let row = min(max(Int(location.y / step), 0), 6)
        return heatmap.columns[column][row] == nil ? nil : Cell(column: column, row: row)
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
    private func footer(_ shownDay: StatsHeatmap.Day?) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: shownDay.map(Self.description(of:)) ?? " ")
                .uiProbeValue("stats.hovered", value: shownDay.map(Self.description(of:)) ?? "")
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
            ForEach(0...StatsHeatmap.levels, id: \.self) { HeatmapSquares.square(level: $0) }
            Text("More").padding(.leading, 2)
        }
        .foregroundStyle(.secondary)
    }

    static func description(of day: StatsHeatmap.Day) -> String {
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

/// The heatmap's squares with their spoken descriptions. Equatable, so SwiftUI skips it while only the pointer moves
/// and builds it again when the statistics change (#184).
private struct HeatmapSquares: View, Equatable {
    let heatmap: StatsHeatmap

    var body: some View {
        HStack(alignment: .top, spacing: HeatmapView.gap) {
            ForEach(heatmap.columns.indices, id: \.self) { index in
                VStack(spacing: HeatmapView.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        if let day = heatmap.columns[index][row] {
                            Self.square(level: day.level)
                                .accessibilityElement()
                                .accessibilityLabel(HeatmapView.description(of: day))
                        } else {
                            Color.clear.frame(width: HeatmapView.cell, height: HeatmapView.cell)
                        }
                    }
                }
            }
        }
    }

    static func square(level: Int) -> some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(level == 0 ? Color.primary.opacity(0.08)
                             : Color.accentColor.opacity(0.25 + 0.75 * Double(level - 1) / Double(StatsHeatmap.levels - 1)))
            .frame(width: HeatmapView.cell, height: HeatmapView.cell)
    }
}
