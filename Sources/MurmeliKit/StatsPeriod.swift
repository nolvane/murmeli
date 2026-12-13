import Foundation

/// A period of the long-term statistics. All but `allTime` roll: they end today and reach back a fixed
/// number of days (D-23; four periods since #203, D-102). Never stored.
public enum StatsPeriod: String, CaseIterable, Sendable {
    case week, month, year, allTime

    /// Days in the period including today, `nil` for all time.
    public var days: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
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
        guard let first = firstDay(calendar: calendar), let year = StatsPeriod.year.days,
              daysBetween(first, and: now, calendar: calendar) >= year else { return rolling }
        return rolling + [.allTime]
    }

    /// Words of the same number of days right before the period (#203, D-102): nil for all time, and unless the
    /// whole period before lies on or after the first dictation, so a comparison never sets a full period against
    /// a part of one.
    public func wordsInPeriodBefore(_ period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let days = period.days, let first = firstDay(calendar: calendar),
              let end = calendar.date(byAdding: .day, value: -days, to: now),
              let start = calendar.date(byAdding: .day, value: -(days - 1), to: end),
              calendar.startOfDay(for: start) >= calendar.startOfDay(for: first) else { return nil }
        return words(inLastDays: days, now: end, calendar: calendar)
    }

    /// Dictations in the period: per day from version 1.1.0 on (D-23), the running total for all time.
    public func dictations(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let days = period.days else { return totalDictations }
        return dayKeys(inLastDays: days, now: now, calendar: calendar).reduce(0) { $0 + (dictationsByDay[$1] ?? 0) }
    }

    /// The change of the period's words on the period before, in whole percent; nil without words before, so
    /// it never divides by zero.
    public func change(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let before = wordsInPeriodBefore(period, now: now, calendar: calendar), before > 0 else { return nil }
        let words = words(in: period, now: now, calendar: calendar)
        return Int((Double(words - before) / Double(before) * 100).rounded())
    }

    /// One day of the words per day chart.
    public struct DayWords: Equatable, Sendable {
        public let date: Date
        public let words: Int
    }

    /// The words of every day of the period, oldest first, days without a dictation as zero; all time from the
    /// first day on.
    public func wordsPerDay(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> [DayWords] {
        let count: Int
        if let days = period.days {
            count = days
        } else {
            guard let first = firstDay(calendar: calendar) else { return [] }
            count = daysBetween(first, and: now, calendar: calendar) + 1
        }
        return (0..<max(0, count)).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            return DayWords(date: calendar.startOfDay(for: day), words: wordsByDay[Self.dayKey(day, calendar: calendar)] ?? 0)
        }
    }

    /// The most bars the words per day chart draws: past it, all time shows one bar per week, so a bar stays wide
    /// enough to point at (#203, D-102).
    public static let maximumDayBars = 366

    /// The chart's bars: the words per day, or for a longer all time the words per week, each dated by its first day.
    public func wordBars(in period: StatsPeriod, now: Date = Date(), calendar: Calendar = .current) -> [DayWords] {
        let days = wordsPerDay(in: period, now: now, calendar: calendar)
        guard days.count > Self.maximumDayBars else { return days }
        // Weeks counted back from today, so the last bar ends today; the oldest may be shorter.
        var weeks: [DayWords] = []
        var end = days.count
        while end > 0 {
            let start = max(0, end - 7)
            weeks.append(DayWords(date: days[start].date, words: days[start..<end].reduce(0) { $0 + $1.words }))
            end = start
        }
        return weeks.reversed()
    }

    /// How many times as fast as typing at the given speed; nil while there is no speaking speed.
    public func timesFasterThanTyping(in period: StatsPeriod, typingWordsPerMinute: Int, now: Date = Date(),
                                      calendar: Calendar = .current) -> Double? {
        guard let speed = wordsPerMinute(in: period, now: now, calendar: calendar) else { return nil }
        let typing = min(max(typingWordsPerMinute, Self.typingWordsPerMinuteRange.lowerBound),
                         Self.typingWordsPerMinuteRange.upperBound)
        return Double(speed) / Double(typing)
    }

    private func daysBetween(_ start: Date, and end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }
}
