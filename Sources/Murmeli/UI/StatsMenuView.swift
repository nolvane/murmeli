import AppKit
import MurmeliKit
import SwiftUI

/// The statistics at the top of the menu bar menu.
struct StatsMenuView: View {
    let stats: DictationStats
    let typingWordsPerMinute: Int

    /// The narrowest the menu gets: about as wide as its items need in most languages, and wide enough that
    /// every figure's label fits on one line in its column, the longest being Spanish "Palabras por minuto"
    /// (#41, #43). Fixed, so the empty-state sentence and the shortcut hint wrap instead of widening the menu.
    static let width: CGFloat = 252

    /// The labels of the four figures, in grid order. Also used by `demo check` (#44).
    static let labels: [LocalizedStringResource] = ["Words dictated", "Time saved", "Words per minute", "Days in a row"]

    /// The font of those labels.
    static let labelFont = Font.caption

    /// Room between a figure and the thin line next to it.
    private static let lineGap: CGFloat = 10

    /// The text width of one grid column at the view's own width: what a label must fit in (#43). `demo
    /// check` compares the laid-out columns with it.
    static var columnWidth: CGFloat {
        (width - leadingInset - trailingInset - 2 * lineGap - 1) / 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stats.totalWords == 0 {
                Text("Your statistics appear here after your first dictation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("stats.empty")
            } else {
                // Four figures in a grid with thin lines between the columns and the rows, the left column
                // where the row titles start, both columns equally wide (#34, #43).
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        cell(stats.totalWords.formatted(), label: Self.labels[0], top: true)
                            .padding(.trailing, Self.lineGap)
                        Self.verticalLine
                        cell(Self.duration(stats.timeSavedSeconds(typingWordsPerMinute: typingWordsPerMinute)),
                             label: Self.labels[1], top: true)
                            .padding(.leading, Self.lineGap)
                    }
                    Divider().gridCellColumns(3)
                    GridRow {
                        cell(stats.wordsPerMinute.map { $0.formatted() } ?? "…", label: Self.labels[2], top: false)
                            .padding(.trailing, Self.lineGap)
                        Self.verticalLine
                        cell(stats.streakDays().formatted(), label: Self.labels[3], top: false)
                            .padding(.leading, Self.lineGap)
                    }
                }
                // Rows as tall as their content, without asking the menu for more height.
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 4) {
                    row("Last 7 days") { Text("\(stats.wordsInLastWeek()) words") }
                    row("Dictations") { Text(verbatim: stats.totalDictations.formatted()) }
                }
                .font(.callout)
            }
        }
        .padding(.leading, Self.leadingInset)
        .padding(.trailing, Self.trailingInset)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(minWidth: Self.width, maxWidth: .infinity, alignment: .leading)
    }

    /// Where the titles of the menu items start, and where their shortcuts end, so the statistics line up
    /// with them. Measured on macOS 26 and later, where menus have wider insets.
    private static var leadingInset: CGFloat {
        if #available(macOS 26, *) { return 16 }
        return 14
    }

    private static var trailingInset: CGFloat {
        if #available(macOS 26, *) { return 18 }
        return 14
    }

    /// The thin line between the columns, in the system's separator colour, as tall as its row.
    private static var verticalLine: some View {
        Color(nsColor: .separatorColor)
            .frame(width: 1)
            .gridCellUnsizedAxes(.vertical)
    }

    /// A figure large with its label small below it, on one line each (#43).
    private func cell(_ value: String, label: LocalizedStringResource, top: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Self.labelFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.top, top ? 0 : 7)
        .padding(.bottom, top ? 7 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .uiProbeWidth("stats.column", item: label.key)
    }

    private func row<Value: View>(_ title: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
        HStack {
            Text(title)
            Spacer()
            value().foregroundStyle(.secondary).monospacedDigit()
        }
    }

    /// "1 h 5 min" in the user's language.
    static func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: seconds.rounded()) ?? ""
    }

    /// A menu item that shows this view. Built fresh each time the menu opens. The menu can be wider
    /// than the view (a long status line while the model loads), so the view grows with it and its
    /// numbers end where the shortcuts end.
    @MainActor
    static func menuItem(stats: DictationStats, typingWordsPerMinute: Int) -> NSMenuItem {
        hostedItem(StatsMenuView(stats: stats, typingWordsPerMinute: typingWordsPerMinute))
    }

    /// The shortcut hint under the status line, one grey line per shortcut. A view at the statistics'
    /// width, so a long hint wraps instead of setting the menu's width as a title would (#41).
    @MainActor
    static func hintItem(lines: [String]) -> NSMenuItem {
        let item = hostedItem(
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines, id: \.self) { line in
                    Text(verbatim: line).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)
            .padding(.vertical, 2)
            .frame(minWidth: width, maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine))
        // No title: a menu sizes itself to its titles, which would bring the width back. VoiceOver reads the
        // view, whose lines form one accessibility element.
        return item
    }

    /// The menu stretches the view to its own width (autoresizing), so the hosting view must not report a
    /// size of its own; its height is measured once, at the fixed width.
    @MainActor
    private static func hostedItem<V: View>(_ view: V) -> NSMenuItem {
        let height = NSHostingController(rootView: view)
            .sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: width, height: height.rounded(.up))
        host.autoresizingMask = [.width]
        let item = NSMenuItem()
        item.view = host
        return item
    }
}
