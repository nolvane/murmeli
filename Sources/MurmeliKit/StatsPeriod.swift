import Foundation

/// A period of the long-term statistics. All but `allTime` roll: they end today and reach back a fixed
/// number of days (D-23). Never stored.
public enum StatsPeriod: String, CaseIterable, Sendable {
    case week, month, quarter, halfYear, year, allTime

    /// Days in the period including today, `nil` for all time.
    public var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .halfYear: return 182
        case .year: return 365
        case .allTime: return nil
        }
    }
}

extension DictationStats {
    /// Words in the period. All time is the running total, so it also counts days that version 1.x
    /// no longer kept per day.
    public func words(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let days = period.days else { return totalWords }
        return words(inLastDays: days, now: now, calendar: calendar)
    }

    /// Speaking seconds in the period; days from before 1.2.0 are estimated (D-34).
    public func speakingSeconds(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Double {
        guard let days = period.days else { return totalSpeakingSeconds }
        let firstFullDay = firstFullSecondsDay(calendar: calendar)
        return dayKeys(inLastDays: days, now: now, calendar: calendar)
            .reduce(0) { $0 + speakingSeconds(onDay: $1, firstFullDay: firstFullDay) }
    }

    /// Words per minute in the period, `nil` below 10 seconds of speaking.
    public func wordsPerMinute(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        Self.wordsPerMinute(words: words(in: period, now: now, calendar: calendar),
                            speakingSeconds: speakingSeconds(in: period, now: now, calendar: calendar))
    }

    /// Time saved in the period compared with typing its words at the given speed.
    public func timeSavedSeconds(in period: StatsPeriod, typingWordsPerMinute: Int, now: Date = Date(),
                                 calendar: Calendar = .current) -> Double {
        Self.timeSaved(words: words(in: period, now: now, calendar: calendar),
                       speakingSeconds: speakingSeconds(in: period, now: now, calendar: calendar),
                       typingWordsPerMinute: typingWordsPerMinute)
    }

    /// Days with at least one dictation in the period.
    public func activeDays(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let days = period.days else { return wordsByDay.count }
        return dayKeys(inLastDays: days, now: now, calendar: calendar).filter { wordsByDay[$0] != nil }.count
    }

    /// The periods worth showing: all time only once the data reaches back further than a year.
    public func availablePeriods(now: Date = Date(), calendar: Calendar = .current) -> [StatsPeriod] {
        let rolling = StatsPeriod.allCases.filter { $0 != .allTime }
        guard let since, let year = StatsPeriod.year.days,
              daysBetween(since, and: now, calendar: calendar) >= year else { return rolling }
        return rolling + [.allTime]
    }

    /// When the data starts, if that is inside the period, so a total can say "since …".
    public func dataStart(for period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let since else { return nil }
        guard let days = period.days else { return since }
        return daysBetween(since, and: now, calendar: calendar) < days ? since : nil
    }

    private func daysBetween(_ start: Date, and end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}
