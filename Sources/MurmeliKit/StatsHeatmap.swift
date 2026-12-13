import Foundation

/// The days of the last weeks as a grid, like a contribution graph: one column per week, starting on the
/// calendar's first weekday, today in the last column (D-23).
public struct StatsHeatmap: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let date: Date
        public let words: Int
        /// The day's dictations, `nil` for a day from before they were counted (#35).
        public let dictations: Int?
        /// 0 without dictation, else 1 to 4: the quarter of the shown active days this day falls in.
        public let level: Int
    }

    public struct MonthLabel: Equatable, Sendable {
        /// The column that holds the month's first day.
        public let column: Int
        /// The month's first day.
        public let date: Date
    }

    public static let levels = 4

    /// Columns of 7 days each; days after today are `nil`.
    public let columns: [[Day?]]
    public let months: [MonthLabel]

    public init(stats: DictationStats, weeks: Int = 53, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let weekdayOffset = (calendar.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        let weeks = max(1, weeks)
        let start = calendar.date(byAdding: .day, value: -weekdayOffset - 7 * (weeks - 1), to: today) ?? today

        var dates: [[Date?]] = []
        for week in 0..<weeks {
            dates.append((0..<7).map { weekday in
                guard let date = calendar.date(byAdding: .day, value: week * 7 + weekday, to: start),
                      date <= today else { return nil }
                return date
            })
        }

        func words(_ date: Date) -> Int { stats.wordsByDay[DictationStats.dayKey(date, calendar: calendar)] ?? 0 }
        func dictations(_ date: Date) -> Int? {
            let key = DictationStats.dayKey(date, calendar: calendar)
            return stats.countsAllDictations(on: key, calendar: calendar) ? stats.dictationsByDay[key] ?? 0 : nil
        }
        let active = dates.flatMap { $0 }.compactMap { $0 }.map(words).filter { $0 > 0 }.sorted()

        columns = dates.map { column in
            column.map { date in
                date.map {
                    Day(date: $0, words: words($0), dictations: dictations($0),
                        level: Self.level(of: words($0), among: active))
                }
            }
        }
        months = dates.enumerated().compactMap { index, column in
            column.compactMap { $0 }.first { calendar.component(.day, from: $0) == 1 }
                .map { MonthLabel(column: index, date: $0) }
        }
    }

    /// The share of active days with at most these words, in quarters: the busiest days are 4, and on a
    /// single active day that day is 4 too.
    static func level(of words: Int, among sortedActive: [Int]) -> Int {
        guard words > 0, !sortedActive.isEmpty else { return 0 }
        let atMost = sortedActive.lastIndex { $0 <= words }.map { $0 + 1 } ?? 0
        let share = Double(atMost) / Double(sortedActive.count)
        return min(levels, max(1, Int((share * Double(levels)).rounded(.up))))
    }
}
