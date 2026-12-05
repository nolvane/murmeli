import Foundation

/// Counts how much you dictate. Only numbers are kept, never any text.
public struct DictationStats: Codable, Equatable, Sendable {
    public private(set) var totalWords = 0
    public private(set) var totalDictations = 0
    /// Time spent speaking in dictations that were written, in seconds.
    public private(set) var totalSpeakingSeconds: Double = 0
    /// Words per day, keyed by "yyyy-MM-dd" in the calendar's time zone, kept for good (D-23).
    public private(set) var wordsByDay: [String: Int] = [:]
    /// Dictations per day, keyed like `wordsByDay`, counted from version 1.1.0 on (#35, D-23).
    public private(set) var dictationsByDay: [String: Int] = [:]
    /// Speaking seconds per day, keyed like `wordsByDay`, counted from version 1.2.0 on (D-34). Older days
    /// are estimated from the average speaking speed.
    public private(set) var speakingSecondsByDay: [String: Double] = [:]
    public private(set) var since: Date?

    /// Typing speed used to estimate the time saved until you set your own (D-20). A large typing study
    /// (Aalto University, 2018) measured about 52 words per minute for copying text; 60 sits above that,
    /// so the time saved errs on the low side.
    public static let defaultTypingWordsPerMinute = 60
    /// The default of version 1.0.0, kept for installations that never set their own.
    public static let legacyTypingWordsPerMinute = 40
    public static let typingWordsPerMinuteRange = 10...250
    public init() {}

    /// Statistics saved before `dictationsByDay` existed load with every count kept: that key alone may be
    /// missing, since failing the whole decoding would start the statistics from zero.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalWords = try container.decode(Int.self, forKey: .totalWords)
        totalDictations = try container.decode(Int.self, forKey: .totalDictations)
        totalSpeakingSeconds = try container.decode(Double.self, forKey: .totalSpeakingSeconds)
        wordsByDay = try container.decode([String: Int].self, forKey: .wordsByDay)
        dictationsByDay = try container.decodeIfPresent([String: Int].self, forKey: .dictationsByDay) ?? [:]
        speakingSecondsByDay = try container.decodeIfPresent([String: Double].self,
                                                            forKey: .speakingSecondsByDay) ?? [:]
        since = try container.decodeIfPresent(Date.self, forKey: .since)
    }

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
        dictationsByDay[key, default: 0] += 1
        speakingSecondsByDay[key, default: 0] += max(0, speakingSeconds)
    }

    /// Whether `dictationsByDay` holds every dictation of this day: true from the first full day it was
    /// counted on, and for every day if it was counted from the very first dictation.
    public func countsAllDictations(on key: String, calendar: Calendar = .current) -> Bool {
        guard let first = dictationsByDay.keys.min() else { return false }
        if let since, Self.dayKey(since, calendar: calendar) == first { return key >= first }
        return key > first
    }

    /// Words per minute while speaking, `nil` until there is enough to say something.
    public var wordsPerMinute: Int? {
        Self.wordsPerMinute(words: totalWords, speakingSeconds: totalSpeakingSeconds)
    }

    /// Time saved compared with typing the same words at the given speed.
    public func timeSavedSeconds(typingWordsPerMinute: Int) -> Double {
        Self.timeSaved(words: totalWords, speakingSeconds: totalSpeakingSeconds,
                       typingWordsPerMinute: typingWordsPerMinute)
    }

    /// Words per minute, `nil` below 10 seconds of speaking.
    static func wordsPerMinute(words: Int, speakingSeconds: Double) -> Int? {
        guard speakingSeconds >= 10 else { return nil }
        return Int((Double(words) / (speakingSeconds / 60)).rounded())
    }

    static func timeSaved(words: Int, speakingSeconds: Double, typingWordsPerMinute: Int) -> Double {
        let speed = Double(min(max(typingWordsPerMinute, Self.typingWordsPerMinuteRange.lowerBound),
                               Self.typingWordsPerMinuteRange.upperBound))
        return max(0, Double(words) * 60 / speed - speakingSeconds)
    }

    /// The first day whose speaking seconds were counted in full: the first counted day if counting began
    /// with the very first dictation, else the day after it, since the day of the update also holds words
    /// from before it (D-34). `nil` while nothing was counted.
    func firstFullSecondsDay(calendar: Calendar) -> String? {
        guard let first = speakingSecondsByDay.keys.min() else { return nil }
        if let since, Self.dayKey(since, calendar: calendar) == first { return first }
        // With no later day yet, a key that sorts after `first` and before any later day ("~" follows digits).
        return speakingSecondsByDay.keys.filter { $0 > first }.min() ?? "\(first)~"
    }

    /// Speaking seconds of one day: as counted from its first full day on, otherwise its words at the
    /// average speaking speed (D-34).
    func speakingSeconds(onDay key: String, firstFullDay: String?) -> Double {
        if let firstFullDay, key >= firstFullDay, let seconds = speakingSecondsByDay[key] { return seconds }
        guard let words = wordsByDay[key], totalWords > 0 else { return 0 }
        return Double(words) * totalSpeakingSeconds / Double(totalWords)
    }

    /// The day keys of the last `days` days including today, newest first.
    func dayKeys(inLastDays days: Int, now: Date, calendar: Calendar) -> [String] {
        (0..<max(0, days)).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: now).map { Self.dayKey($0, calendar: calendar) }
        }
    }

    /// Words in the last 7 days including today.
    public func wordsInLastWeek(now: Date = Date(), calendar: Calendar = .current) -> Int {
        words(inLastDays: 7, now: now, calendar: calendar)
    }

    /// Words in the last `days` days including today.
    public func words(inLastDays days: Int, now: Date = Date(), calendar: Calendar = .current) -> Int {
        dayKeys(inLastDays: days, now: now, calendar: calendar).reduce(0) { $0 + (wordsByDay[$1] ?? 0) }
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

    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
