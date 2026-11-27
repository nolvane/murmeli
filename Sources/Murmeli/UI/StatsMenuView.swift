import AppKit
import MurmeliKit
import SwiftUI

/// The statistics at the top of the menu bar menu.
struct StatsMenuView: View {
    let stats: DictationStats
    let typingWordsPerMinute: Int

    static let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stats.totalWords == 0 {
                Text("Your statistics appear here after your first dictation.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    tile(stats.totalWords.formatted(), label: "Words dictated")
                    tile(Self.duration(stats.timeSavedSeconds(typingWordsPerMinute: typingWordsPerMinute)),
                         label: "Time saved")
                    tile(stats.wordsPerMinute.map { $0.formatted() } ?? "…", label: "Words per minute")
                }
                VStack(spacing: 4) {
                    row("Last 7 days") { Text("\(stats.wordsInLastWeek()) words") }
                    row("Dictations") { Text(verbatim: stats.totalDictations.formatted()) }
                    row("Days in a row") { Text("\(stats.streakDays()) days") }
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

    private func tile(_ value: String, label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value)
                .font(.system(.title2, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    /// A menu item that shows this view. Built fresh each time the menu opens. The menu is often wider
    /// than the view (a long shortcut hint), so the view grows with it and its numbers end where the
    /// shortcuts end.
    @MainActor
    static func menuItem(stats: DictationStats, typingWordsPerMinute: Int) -> NSMenuItem {
        let view = StatsMenuView(stats: stats, typingWordsPerMinute: typingWordsPerMinute)
        // The menu stretches the view to its own width (autoresizing), so the hosting view must not
        // report a size of its own; its height is measured once here.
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
