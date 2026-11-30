import Foundation

/// Counts how much you dictate. Only numbers are kept, never any text.
public struct DictationStats: Codable, Equatable, Sendable {
    public private(set) var totalWords = 0
    public private(set) var totalDictations = 0
    /// Time spent speaking in dictations that were written, in seconds.
    public private(set) var totalSpeakingSeconds: Double = 0
    /// Words per day, keyed by "yyyy-MM-dd" in the calendar's time zone. Older days are dropped.
    public private(set) var wordsByDay: [String: Int] = [:]
    public private(set) var since: Date?

    /// Typing speed used to estimate the time saved until you set your own (D-20). A large typing study
    /// (Aalto University, 2018) measured about 52 words per minute for copying text; 60 sits above that,
    /// so the time saved errs on the low side.
    public static let defaultTypingWordsPerMinute = 60
    /// The default of version 1.0.0, kept for installations that never set their own.
    public static let legacyTypingWordsPerMinute = 40
    public static let typingWordsPerMinuteRange = 10...250
    /// Days of per-day counts that are kept, enough for the streak and the last 7 days.
    static let daysKept = 400

    public init() {}

    public static func wordCount(of text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            .count
    }

    public mutating func record(text: String, speakingSeconds: Double, at date: Date = Date(),
                                calendar: Calendar = .current) {
        let words = Self.wordCount(of: text)
        guard words > 0 else { return }
        totalWords += words
        totalDictations += 1
        totalSpeakingSeconds += max(0, speakingSeconds)
        since = since ?? date
        let key = Self.dayKey(date, calendar: calendar)
        wordsByDay[key, default: 0] += words
        prune(before: calendar.date(byAdding: .day, value: -Self.daysKept, to: date) ?? date, calendar: calendar)
    }

    /// Words per minute while speaking, `nil` until there is enough to say something.
    public var wordsPerMinute: Int? {
        guard totalSpeakingSeconds >= 10 else { return nil }
        return Int((Double(totalWords) / (totalSpeakingSeconds / 60)).rounded())
    }

    /// Time saved compared with typing the same words at the given speed.
    public func timeSavedSeconds(typingWordsPerMinute: Int) -> Double {
        let speed = Double(min(max(typingWordsPerMinute, Self.typingWordsPerMinuteRange.lowerBound),
                               Self.typingWordsPerMinuteRange.upperBound))
        return max(0, Double(totalWords) * 60 / speed - totalSpeakingSeconds)
    }

    /// Words in the last 7 days including today.
    public func wordsInLastWeek(now: Date = Date(), calendar: Calendar = .current) -> Int {
        (0..<7).reduce(0) { sum, offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { return sum }
            return sum + (wordsByDay[Self.dayKey(day, calendar: calendar)] ?? 0)
        }
    }

    /// Days in a row with at least one dictation, ending today, or yesterday if nothing yet today.
    public func streakDays(now: Date = Date(), calendar: Calendar = .current) -> Int {
        var day = now
        if wordsByDay[Self.dayKey(day, calendar: calendar)] == nil {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while wordsByDay[Self.dayKey(day, calendar: calendar)] != nil {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private mutating func prune(before cutoff: Date, calendar: Calendar) {
        let cutoffKey = Self.dayKey(cutoff, calendar: calendar)
        wordsByDay = wordsByDay.filter { $0.key >= cutoffKey }
    }
}
