import AppKit
import MurmeliKit
import SwiftUI

/// The statistics at the top of the menu bar menu.
struct StatsMenuView: View {
    let stats: DictationStats
    let typingWordsPerMinute: Int

    /// The narrowest the menu gets: about as wide as its items need in most languages, wide enough for
    /// long figures in every language (#41). Fixed, so the empty-state sentence and the shortcut hint wrap
    /// instead of widening the menu.
    static let width: CGFloat = 240

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stats.totalWords == 0 {
                Text("Your statistics appear here after your first dictation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Four tiles in two rows, the left column where the row titles start and the right one
                // where their values end, at any menu width (#34, #41).
                Grid(horizontalSpacing: Self.tileGap, verticalSpacing: Self.tileGap) {
                    GridRow {
                        tile(stats.totalWords.formatted(), label: "Words dictated")
                        tile(Self.duration(stats.timeSavedSeconds(typingWordsPerMinute: typingWordsPerMinute)),
                             label: "Time saved")
                    }
                    GridRow {
                        tile(stats.wordsPerMinute.map { $0.formatted() } ?? "…", label: "Words per minute")
                        tile(stats.streakDays().formatted(), label: "Days in a row")
                    }
                }
                // Rows as tall as their tallest tile, without asking the menu for more height.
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

    private static let tileGap: CGFloat = 6

    /// A figure large with its label small below it, in a rounded box with the system's light grey fill
    /// (owner's decision on #41); both tiles of a row are equally tall.
    private func tile(_ value: String, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // Shrinks only for a figure too wide for its tile, never for a label that wraps.
                .fixedSize(horizontal: false, vertical: true)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
