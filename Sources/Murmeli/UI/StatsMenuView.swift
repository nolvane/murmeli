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
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(width: Self.width, alignment: .leading)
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

    /// A menu item that shows this view. Built fresh each time the menu opens.
    @MainActor
    static func menuItem(stats: DictationStats, typingWordsPerMinute: Int) -> NSMenuItem {
        let host = NSHostingView(rootView: StatsMenuView(stats: stats, typingWordsPerMinute: typingWordsPerMinute))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let item = NSMenuItem()
        item.view = host
        return item
    }
}
