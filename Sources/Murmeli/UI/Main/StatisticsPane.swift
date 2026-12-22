import MurmeliKit
import SwiftUI

/// Long-term statistics as the design system's Statistics component (#203, D-102; #214, D-109): the period in the page's
/// header, four tiles of the chosen period (D-34), the words per day as bars, the year as an activity grid, and at the end a
/// quiet line since when Murmeli is used (#67) with Reset statistics…. The typing speed lives in Settings → General.
/// Shown as the main window's Statistics section (#118, D-54).
struct StatisticsPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var stats: StatsStore
    /// A day shown as if the pointer were on it in the activity grid, for the previews.
    var previewHoveredDay: Date?
    /// A bar shown as if the pointer were on it, for the previews.
    var previewHoveredBar: Date?
    /// Off only for the previews, which picture the whole page at its own height.
    var fillsWindow = true

    @State private var period: StatsPeriod = .week
    @State private var confirmingStatsReset = false
    @State private var width: CGFloat = 0
    /// The activity card's inner width, which the grid fills (D-126).
    @State private var activityWidth: CGFloat = 0
    /// Tiles or charts are beneath the header.
    @State private var scrolled = false

    /// Below this content width the tiles go two by two.
    static let tilesInOneRowWidth: CGFloat = 560
    static let identifier = "stats.page"

    private var isEmpty: Bool { stats.stats.totalWords == 0 }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(String(localized: "Statistics"), scrolled: scrolled) {
            } secondLine: {
                periodControl
            }
            if isEmpty {
                empty
                closing
                    .padding(.horizontal, DesignScale.pageMargin)
                    .padding(.bottom, DesignScale.xl)
            } else if fillsWindow {
                ScrollView(.vertical) { content.background(ScrollWatch(scrolled: $scrolled)) }
                    .onDisappear { scrolled = false }
            } else {
                content
            }
        }
        .background(.look(.surfaceContent))
        .murmeliLook()
    }

    // MARK: - Period

    /// The period shown: the one chosen, or 7 days when that one is gone (all time after a reset).
    private var shownPeriod: StatsPeriod {
        stats.stats.availablePeriods().contains(period) ? period : .week
    }

    private var periodControl: some View {
        LookSegments("Period", selection: Binding(get: { shownPeriod }, set: { period = $0 }),
                     choices: stats.stats.availablePeriods().map { (title: Self.title(of: $0), value: $0) })
            .fixedSize()
            .disabled(isEmpty)
            .uiProbe("stats.periodControl", item: isEmpty ? "disabled" : shownPeriod.rawValue)
            .uiProbeValue("stats.period", value: shownPeriod.rawValue)
            .uiProbeFrame("page.segments", item: "period")
    }

    static func title(of period: StatsPeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "7 days"
        case .month: return "30 days"
        case .year: return "Year"
        case .allTime: return "All"
        }
    }

    // MARK: - Page

    private var content: some View {
        VStack(alignment: .leading, spacing: DesignScale.xl) {
            tiles
            card(title: "Words per day") {
                let bars = stats.stats.wordBars(in: shownPeriod)
                WordBarsView(bars: bars, weekly: bars.count < stats.stats.wordsPerDay(in: shownPeriod).count,
                             previewHoveredBar: previewHoveredBar)
            }
            card(title: "Activity") {
                // The grid fills the card's inner width (#227, D-126), measured where it stands: a frame that never asks for
                // more than it is given, so a narrower window narrows the grid instead of the grid holding the page open.
                HeatmapView(heatmap: StatsHeatmap(stats: stats.stats), previewHoveredDay: previewHoveredDay,
                            // Until the card is measured, the page's width less its margins and the card's padding, so
                            // the first frame already has the right squares.
                            width: activityWidth > 0 ? activityWidth
                                : max(width - 2 * DesignScale.pageMargin - 2 * DesignScale.l, 0))
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .background {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { activityWidth = proxy.size.width }
                                .onChange(of: proxy.size.width) { _, new in activityWidth = new }
                        }
                    }
            }
            closing
        }
        .padding(.horizontal, DesignScale.pageMargin)
        .padding(.top, DesignScale.xs)
        .padding(.bottom, DesignScale.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { width = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, new in width = new }
            }
        }
        .uiProbeFrame(Self.identifier, item: "content")
    }

    /// The page's end: "Day N with Murmeli · Since <date> · Counts only, never what you said", quiet, from the pieces #67
    /// already says, and Reset statistics….
    private var closing: some View {
        HStack(alignment: .center, spacing: DesignScale.l) {
            Text(verbatim: closingLine)
                .font(.look(.help))
                .foregroundStyle(.look(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .uiProbe(stats.stats.daysUsingMurmeli() == nil ? "stats.noJourney" : "stats.journey")
            Button("Reset statistics…") { confirmingStatsReset = true }
                .disabled(isEmpty)
                .uiProbe("stats.reset", item: isEmpty ? "disabled" : "enabled")
                .uiProbeFrame("stats.reset", item: "button")
                .confirmationDialog("Reset the statistics?", isPresented: $confirmingStatsReset) {
                    Button("Reset", role: .destructive) { stats.reset() }
                } message: {
                    Text("Everything starts again from zero: words dictated, time saved, words per minute, days with dictation, the activity, days in a row, the longest run and the days with Murmeli, which start again at day 1 with your next dictation, and how often each dictionary entry was used. Your typing speed stays as it is.")
                }
        }
    }

    private var closingLine: String {
        var parts: [String] = []
        let data = stats.stats
        if let day = data.daysUsingMurmeli(), let first = data.firstDay() {
            parts.append(String(localized: "Day \(day) with Murmeli"))
            parts.append(String(localized: "Since \(first.formatted(date: .long, time: .omitted))"))
        }
        parts.append(String(localized: "Counts only, never what you said"))
        return parts.joined(separator: " · ")
    }

    // MARK: - Tiles

    private var tiles: some View {
        let all = tileContents
        let oneRow = width == 0 || width - 2 * DesignScale.pageMargin >= Self.tilesInOneRowWidth
        return Group {
            if oneRow {
                HStack(alignment: .top, spacing: DesignScale.m) {
                    ForEach(all.indices, id: \.self) { tile(all[$0]) }
                }
                // As tall as the tallest tile, each.
                .fixedSize(horizontal: false, vertical: true)
                .uiProbe("stats.tiles", item: "row")
            } else {
                VStack(spacing: DesignScale.m) {
                    HStack(alignment: .top, spacing: DesignScale.m) { tile(all[0]); tile(all[1]) }
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: DesignScale.m) { tile(all[2]); tile(all[3]) }
                        .fixedSize(horizontal: false, vertical: true)
                }
                .uiProbe("stats.tiles", item: "grid")
            }
        }
    }

    struct TileContent {
        let value: String
        let label: LocalizedStringKey
        let context: String?
        let id: String
        /// The symbol in the tile's accent circle (#227, D-126).
        let symbol: String
    }

    private var tileContents: [TileContent] {
        let data = stats.stats
        let period = shownPeriod
        let typing = settings.typingWordsPerMinute
        let speed = data.wordsPerMinute(in: period)
        return [
            TileContent(value: data.words(in: period).formatted(), label: "Words dictated",
                        context: Self.wordsContext(data, period: period), id: "words", symbol: "text.alignleft"),
            TileContent(value: StatsMenuView.duration(data.timeSavedSeconds(in: period, typingWordsPerMinute: typing)),
                        label: "Time saved", context: String(localized: "Typing at \(typing) words a minute"), id: "saved",
                        symbol: "clock"),
            TileContent(value: speed.map { $0.formatted() } ?? "…", label: "Words per minute",
                        context: data.timesFasterThanTyping(in: period, typingWordsPerMinute: typing).map {
                            String(localized: "\($0.formatted(.number.precision(.fractionLength(1))))× as fast as typing")
                        }, id: "speed", symbol: "gauge.with.needle"),
            TileContent(value: data.activeDays(in: period).formatted(), label: "Days with dictation",
                        context: String(localized: "\(data.streakDays()) in a row · longest \(data.longestStreakDays())"),
                        id: "days", symbol: "calendar"),
        ]
    }

    /// The change on the period before, or, with nothing to compare, the dictations of the period.
    static func wordsContext(_ data: DictationStats, period: StatsPeriod, now: Date = Date()) -> String {
        if let change = data.change(in: period, now: now) {
            let percent = (Double(change) / 100).formatted(.percent.sign(strategy: .always()))
            switch period {
            case .week: return String(localized: "\(percent) on the 7 days before")
            case .month: return String(localized: "\(percent) on the 30 days before")
            case .year, .allTime: return String(localized: "\(percent) on the year before")
            }
        }
        return String(localized: "\(data.dictations(in: period, now: now)) dictations")
    }

    /// A tile: an accent symbol in a light accent circle, the figure, its name and a context line, on the page with a
    /// hairline (#227, D-126; the hairline of D-109).
    private func tile(_ content: TileContent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: content.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.look(.accent))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.look(.accentSoft)))
                .padding(.bottom, DesignScale.s)
                .accessibilityHidden(true)
                .uiProbeValue("stats.tile.symbol.\(content.id)", value: content.symbol)
            Text(verbatim: content.value)
                .font(.look(.figure))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(content.label)
                .font(.look(.rowLabel))
                .lineLimit(2)
            if let context = content.context {
                Text(verbatim: context)
                    .font(.look(.help))
                    .foregroundStyle(.look(.textSecondary))
                    .lineLimit(3)
                    .padding(.top, 2)
                    .uiProbeValue("stats.tile.context.\(content.id)", value: context)
            }
        }
        .padding(DesignScale.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous).strokeBorder(.look(.separator)))
        .accessibilityElement(children: .combine)
        .uiProbe("stats.tile", item: content.id)
        .uiProbeValue("stats.tile.value.\(content.id)", value: content.value)
        .uiProbeFrame("stats.tile.frame", item: content.id)
    }

    private func card(title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            Text(title).font(.look(.section))
            content()
        }
        .padding(DesignScale.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous).strokeBorder(.look(.separator)))
    }

    // MARK: - Empty

    private var empty: some View {
        EmptyPage("No dictations yet", symbol: "chart.bar", text: "Your first one shows up here.")
            .frame(maxHeight: fillsWindow ? .infinity : nil)
            .uiProbe("stats.empty.page")
    }
}

/// The words per day (or per week, D-102) as bars in the accent color, days without a dictation as a stub. The bars
/// are one drawing that does not change while the pointer moves. The bar pointed at or chosen with the arrow keys is drawn
/// again in the full accent over the others, which are lighter while one is marked, and the line under the bars names it
/// (#203, #184; no box around the day since #227, D-126).
struct WordBarsView: View {
    let bars: [DictationStats.DayWords]
    var weekly = false
    var previewHoveredBar: Date?

    @State private var hovered: Int?
    @FocusState private var focused: Bool

    static let height: CGFloat = 120

    private var shown: Int? {
        if let hovered { return hovered }
        guard let date = previewHoveredBar else { return nil }
        return bars.firstIndex { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    var body: some View {
        let index = shown
        let scale = WordChart.scale(highest: bars.map(\.words).max() ?? 0)
        let scaleWidth = WordBarsAxes.scaleWidth(scale)
        VStack(alignment: .leading, spacing: DesignScale.xs) {
            GeometryReader { proxy in
                let marked = index.flatMap { bars.indices.contains($0) ? $0 : nil }
                WordBarsDrawing(bars: bars)
                    .equatable()
                    // Lighter while one is marked: a property of the drawn layer, so the bars aren't drawn again.
                    .opacity(marked == nil ? 1 : 0.55)
                    .overlay(alignment: .topLeading) {
                        if let marked {
                            let bar = WordBarsDrawing.bar(marked, of: bars, in: proxy.size)
                            // In the accent, also a day without words, so the stub shows it is the one marked.
                            bar.path.fill(.look(.accent))
                                .allowsHitTesting(false)
                                .uiProbeValue("stats.bars.marked", value: String(marked))
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            let next = Self.index(at: location.x, width: proxy.size.width, count: bars.count)
                            if next != hovered { hovered = next }
                        case .ended:
                            if hovered != nil { hovered = nil }
                        }
                    }
            }
            .frame(height: Self.height)
            // The scale left of the bars, its lines behind them, and the days under them (#290, D-152).
            .padding(.leading, scaleWidth)
            .padding(.top, WordBarsAxes.top)
            .padding(.bottom, WordBarsAxes.bottom)
            .background { WordBarsAxes(bars: bars, scale: scale).equatable() }
            .uiProbeFrame("stats.bars", item: "chart")
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onMoveCommand { direction in
                guard !bars.isEmpty else { return }
                let current = hovered ?? bars.count - 1
                switch direction {
                case .left: hovered = max(0, current - 1)
                case .right: hovered = min(bars.count - 1, current + 1)
                default: break
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Words per day"))
            .accessibilityChildren {
                ForEach(bars.indices, id: \.self) { index in
                    Rectangle().accessibilityLabel(Text(verbatim: Self.description(of: bars[index], weekly: weekly)))
                }
            }
            Text(verbatim: index.flatMap { bars.indices.contains($0) ? Self.description(of: bars[$0], weekly: weekly) : nil } ?? " ")
                .font(.look(.caption))
                .lineLimit(1)
                .uiProbeValue("stats.bars.hovered",
                              value: index.flatMap { bars.indices.contains($0) ? Self.description(of: bars[$0], weekly: weekly) : nil } ?? "")
                .accessibilityHidden(true)
        }
    }

    static func index(at x: CGFloat, width: CGFloat, count: Int) -> Int? {
        guard count > 0, width > 0 else { return nil }
        return min(max(Int(x / (width / CGFloat(count))), 0), count - 1)
    }

    static func description(of bar: DictationStats.DayWords, weekly: Bool) -> String {
        let date = bar.date.formatted(date: .long, time: .omitted)
        let words = String(localized: "\(bar.words) words")
        if weekly {
            return String(localized: "Week of \(date): \(words)",
                          comment: "A bar of the statistics' words per week: the week's first day and its words")
        }
        return String(localized: "\(date): \(words)",
                      comment: "A day in the statistics heatmap: its date and how many words were dictated")
    }
}

/// The bars themselves, drawn at once. Equatable, so pointing does not draw them again.
struct WordBarsDrawing: View, Equatable {
    let bars: [DictationStats.DayWords]

    var body: some View {
        Canvas { context, size in
            let most = Self.most(of: bars)
            for index in bars.indices {
                context.fill(Self.bar(index, of: bars, most: most, in: size).path,
                             with: .style(.look(bars[index].words == 0 ? .fillControl : .accent)))
            }
        }
        .accessibilityHidden(true)
    }

    /// The value at the top of the chart, the scale's (#290).
    static func most(of bars: [DictationStats.DayWords]) -> CGFloat {
        CGFloat(max(WordChart.scale(highest: bars.map(\.words).max() ?? 0).last ?? 1, 1))
    }

    /// One bar's shape, for the drawing and the marked bar over it, so both are always the same.

    static func bar(_ index: Int, of bars: [DictationStats.DayWords], most: CGFloat? = nil,
                    in size: CGSize) -> (rect: CGRect, path: Path) {
        let most = most ?? Self.most(of: bars)
        let step = size.width / CGFloat(max(bars.count, 1))
        // A bar is at most 24 pt wide, centered in its place; thin bars touch.
        let gap = step >= 4 ? max(min(step * 0.25, 4), step - 24) : 0
        let words = bars[index].words
        let height = words == 0 ? 2 : max(3, size.height * CGFloat(words) / most)
        let rect = CGRect(x: CGFloat(index) * step + gap / 2, y: size.height - height, width: max(step - gap, 0.5), height: height)
        return (rect, Path(roundedRect: rect, cornerRadius: min(2, (step - gap) / 2)))
    }
}

/// What stands around the bars (#290, D-152): the scale with a hairline at its middle and top, and the days under them. Equatable, so
/// pointing at a bar doesn't measure and draw it again; VoiceOver has each bar's day and words already.
struct WordBarsAxes: View, Equatable {
    let bars: [DictationStats.DayWords]
    let scale: [Int]

    /// Room above the bars for the top value's upper half, and below them for the days.
    static let top: CGFloat = 7
    static let bottom: CGFloat = 24
    private static let gap: CGFloat = 8

    struct Placed: Equatable {
        let text: String
        let frame: CGRect
    }

    struct Layout: Equatable {
        let plot: CGRect
        let scale: [Placed]
        let labels: [Placed]
    }

    static func size(_ text: String) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: NSFont.look(.caption)])
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    static func scaleWidth(_ scale: [Int]) -> CGFloat {
        (scale.map { size($0.formatted()).width }.max() ?? 0) + gap
    }

    static func text(for label: WordChart.Label, date: Date) -> String {
        switch label.kind {
        case .weekday: return date.formatted(.dateTime.weekday(.abbreviated))
        case .day: return date.formatted(.dateTime.day().month(.abbreviated))
        case .month: return date.formatted(.dateTime.month(.abbreviated))
        case .year: return date.formatted(.dateTime.year())
        }
    }

    /// Where everything stands in a chart of this size, for the drawing and its check.
    static func layout(_ bars: [DictationStats.DayWords], scale: [Int], in size: CGSize) -> Layout {
        let left = scaleWidth(scale)
        let plot = CGRect(x: left, y: top, width: max(size.width - left, 0), height: max(size.height - top - bottom, 0))
        let highest = CGFloat(max(scale.last ?? 1, 1))
        let values = scale.map { value in
            let text = value.formatted(), own = Self.size(text)
            return Placed(text: text, frame: CGRect(x: left - gap - own.width, y: plot.maxY - plot.height * CGFloat(value) / highest - own.height / 2,
                                                    width: own.width, height: own.height))
        }
        let step = plot.width / CGFloat(max(bars.count, 1))
        for labels in WordChart.labels(for: bars.map(\.date)) {
            let texts = labels.map { text(for: $0, date: bars[$0.bar].date) }
            let sizes = texts.map(Self.size)
            guard let starts = WordChart.placed(centers: labels.map { Double((CGFloat($0.bar) + 0.5) * step) },
                                                widths: sizes.map { Double($0.width) }, in: Double(plot.width), gap: 6) else { continue }
            let placed = zip(texts, zip(starts, sizes)).map { text, place in
                Placed(text: text, frame: CGRect(x: plot.minX + place.0, y: plot.maxY + 6, width: place.1.width, height: place.1.height))
            }
            return Layout(plot: plot, scale: values, labels: placed)
        }
        return Layout(plot: plot, scale: values, labels: [])
    }

    var body: some View {
        Canvas { context, size in
            let layout = Self.layout(bars, scale: scale, in: size)
            for (index, value) in layout.scale.enumerated() {
                if index > 0 {
                    let y = value.frame.midY.rounded() - 0.5
                    context.fill(Path(CGRect(x: layout.plot.minX, y: y, width: layout.plot.width, height: 1)), with: .style(.look(.separator)))
                }
                draw(value, in: context)
            }
            for label in layout.labels { draw(label, in: context) }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func draw(_ placed: Placed, in context: GraphicsContext) {
        context.draw(Text(verbatim: placed.text).font(.look(.caption)).foregroundStyle(.look(.textSecondary)),
                     at: CGPoint(x: placed.frame.midX, y: placed.frame.midY))
    }
}

/// One square per day, a column per week, with month names above, and below the legend and the day the
/// pointer is on, shown at once (#35). The grid fills the width it is given, with squares up to 16 pt, and keeps that size
/// past it (#227, D-126).
struct HeatmapView: View {
    let heatmap: StatsHeatmap
    var previewHoveredDay: Date?
    /// The width the grid may fill; 0 while it is not known yet, which draws today's smallest squares.
    var width: CGFloat = 0

    /// The square under the pointer; the day itself is read from the current heatmap, so a dictation while
    /// pointing updates the line. A square, not a date: finding the day is one lookup (#184, D-91).
    @State private var hoveredCell: Cell?

    struct Cell: Equatable {
        let column: Int
        let row: Int
    }

    /// A square's size and the gap after it.
    struct Size: Equatable {
        let cell: CGFloat
        let gap: CGFloat
        var step: CGFloat { cell + gap }
    }

    static let smallest = Size(cell: 7, gap: 2)
    static let largestCell: CGFloat = 16

    /// The squares that make `columns` weeks exactly `width` wide: the gap a quarter of a square, at least 2 pt, the square
    /// at most 16 pt (D-126).
    static func size(for width: CGFloat, columns: Int) -> Size {
        guard width > 0, columns > 0 else { return smallest }
        let n = CGFloat(columns)
        // With the gap a quarter of the square: n × cell + (n − 1) × cell / 4 = width.
        var cell = width / (n + (n - 1) / 4)
        var gap = cell / 4
        if gap < 2 {
            gap = 2
            cell = (width - (n - 1) * gap) / n
        }
        if cell > largestCell {
            cell = largestCell
            gap = cell / 4
        }
        return Size(cell: max(cell, 1), gap: gap)
    }

    private var size: Size { Self.size(for: width, columns: heatmap.columns.count) }
    private var gridWidth: CGFloat { CGFloat(heatmap.columns.count) * size.step - size.gap }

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
        let size = size
        return HeatmapSquares(heatmap: heatmap, size: size)
            .equatable()
            .overlay(alignment: .topLeading) {
                if let cell {
                    RoundedRectangle(cornerRadius: 2).stroke(.look(.textPrimary), lineWidth: 1)
                        .frame(width: size.cell + 2, height: size.cell + 2)
                        .offset(x: CGFloat(cell.column) * size.step - 1, y: CGFloat(cell.row) * size.step - 1)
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
                    let next = Self.cell(at: location, in: heatmap, step: size.step)
                    if next != hoveredCell { hoveredCell = next }
                case .ended:
                    if hoveredCell != nil { hoveredCell = nil }
                }
            }
    }

    static func cell(at location: CGPoint, in heatmap: StatsHeatmap, step: CGFloat) -> Cell? {
        guard !heatmap.columns.isEmpty, step > 0 else { return nil }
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
                    .font(.look(.caption))
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize()
                    .offset(x: CGFloat(month.column) * size.step)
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
                .foregroundStyle(.look(.textPrimary))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            legend.fixedSize()
        }
        .font(.look(.caption))
        .frame(width: gridWidth)
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack(spacing: size.gap) {
            Text("Less").padding(.trailing, 2)
            ForEach(0...StatsHeatmap.levels, id: \.self) { HeatmapSquares.square(level: $0, size: size.cell) }
            Text("More").padding(.leading, 2)
        }
        .foregroundStyle(.look(.textSecondary))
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
    let size: HeatmapView.Size

    var body: some View {
        // One drawing, not a view per square: a new width lays out one view instead of 371, so resizing the window keeps up
        // (#227, D-126). VoiceOver still gets one element per day, with its date and words.
        Canvas { context, _ in
            for (column, days) in heatmap.columns.enumerated() {
                for (row, day) in days.enumerated() {
                    guard let day else { continue }
                    var square = context
                    square.opacity = Self.opacity(level: day.level)
                    square.fill(Path(roundedRect: rect(column: column, row: row), cornerRadius: Self.radius(size.cell)),
                                with: .style(.look(day.level == 0 ? .fillControl : .accent)))
                }
            }
        }
        .frame(width: CGFloat(heatmap.columns.count) * size.step - size.gap, height: 7 * size.step - size.gap)
        .accessibilityElement(children: .contain)
        .accessibilityChildren {
            ForEach(heatmap.columns.indices, id: \.self) { column in
                ForEach(0..<7, id: \.self) { row in
                    if let day = heatmap.columns[column][row] {
                        Rectangle()
                            .frame(width: size.cell, height: size.cell)
                            .position(x: rect(column: column, row: row).midX, y: rect(column: column, row: row).midY)
                            .accessibilityLabel(HeatmapView.description(of: day))
                    }
                }
            }
        }
    }

    private func rect(column: Int, row: Int) -> CGRect {
        CGRect(x: CGFloat(column) * size.step, y: CGFloat(row) * size.step, width: size.cell, height: size.cell)
    }

    static func radius(_ cell: CGFloat) -> CGFloat { max(1.5, cell * 0.2) }

    static func opacity(level: Int) -> Double {
        level == 0 ? 1 : 0.25 + 0.75 * Double(level - 1) / Double(StatsHeatmap.levels - 1)
    }

    /// A square of the legend.
    static func square(level: Int, size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius(size))
            .fill(.look(level == 0 ? .fillControl : .accent).opacity(opacity(level: level)))
            .frame(width: size, height: size)
    }
}
