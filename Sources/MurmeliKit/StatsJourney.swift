import Foundation

/// Since when Murmeli is used and the longest run of days with dictation, for the top of Settings →
/// Statistics (#67). Computed from the stored counts only; nothing new is stored.
extension DictationStats {
    /// The day of the first dictation: `since`, or the earliest day with words when that is earlier
    /// (statistics from a version that did not store `since` yet).
    public func firstDay(calendar: Calendar = .current) -> Date? {
        let earliestKey = wordsByDay.keys.min().flatMap { Self.date(ofDayKey: $0, calendar: calendar) }
        switch (since.map { calendar.startOfDay(for: $0) }, earliestKey) {
        case let (since?, earliest?): return min(since, earliest)
        case let (since?, nil): return since
        case let (nil, earliest?): return earliest
        case (nil, nil): return nil
        }
    }

    /// The day number with Murmeli, counting the first day as day 1; nil before the first dictation.
    public func daysUsingMurmeli(now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let first = firstDay(calendar: calendar) else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0) + 1
    }

    /// The most days in a row with a dictation, ever; never below `streakDays`.
    public func longestStreakDays(now: Date = Date(), calendar: Calendar = .current) -> Int {
        var longest = 0
        var run = 0
        var previous: Date?
        for key in wordsByDay.keys.sorted() {
            guard let day = Self.date(ofDayKey: key, calendar: calendar) else { continue }
            if let previous, let next = calendar.date(byAdding: .day, value: 1, to: previous),
               calendar.isDate(next, inSameDayAs: day) {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }
        return max(longest, streakDays(now: now, calendar: calendar))
    }

    /// The start of the day a "yyyy-MM-dd" key names.
    static func date(ofDayKey key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
