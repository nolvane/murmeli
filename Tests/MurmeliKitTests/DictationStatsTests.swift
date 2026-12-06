import Foundation
import Testing
@testable import MurmeliKit

@Suite("Dictation statistics", .timeLimit(.minutes(1)))
struct DictationStatsTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return calendar
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    @Test("Counts words, not punctuation or line breaks")
    func wordCount() {
        #expect(DictationStats.wordCount(of: "Hallo, wie geht's?") == 3)
        #expect(DictationStats.wordCount(of: "Danke.\nBis um 3 Uhr - tschüss") == 6)
        #expect(DictationStats.wordCount(of: "  ") == 0)
    }

    @Test("Adds up words, dictations and speaking time, and ignores empty dictations")
    func totals() {
        var stats = DictationStats()
        stats.record(text: "one two three", speakingSeconds: 2, at: date(10), calendar: calendar)
        stats.record(text: "four five", speakingSeconds: 1.5, at: date(10), calendar: calendar)
        stats.record(text: "", speakingSeconds: 3, at: date(10), calendar: calendar)
        #expect(stats.totalWords == 5)
        #expect(stats.totalDictations == 2)
        #expect(stats.totalSpeakingSeconds == 3.5)
        #expect(stats.since == date(10))
    }

    @Test("Words per minute appear after 10 seconds of speaking")
    func wordsPerMinute() {
        var stats = DictationStats()
        stats.record(text: String(repeating: "word ", count: 20), speakingSeconds: 8, at: date(10), calendar: calendar)
        #expect(stats.wordsPerMinute == nil)
        stats.record(text: String(repeating: "word ", count: 20), speakingSeconds: 8, at: date(10), calendar: calendar)
        #expect(stats.wordsPerMinute == 150)
    }

    @Test("Time saved compares with your typing speed and never goes below zero")
    func timeSaved() {
        var stats = DictationStats()
        // 80 words take 120 s at 40 words per minute and 48 s at 100; spoken in 30 s.
        stats.record(text: String(repeating: "word ", count: 80), speakingSeconds: 30, at: date(10), calendar: calendar)
        #expect(stats.timeSavedSeconds(typingWordsPerMinute: 40) == 90)
        #expect(stats.timeSavedSeconds(typingWordsPerMinute: 100) == 18)
        #expect(stats.timeSavedSeconds(typingWordsPerMinute: 200) == 0)

        var slow = DictationStats()
        slow.record(text: "word", speakingSeconds: 60, at: date(10), calendar: calendar)
        #expect(slow.timeSavedSeconds(typingWordsPerMinute: 40) == 0)
    }

    @Test("A typing speed outside 10 to 250 words per minute is clamped")
    func typingSpeedClamped() {
        var stats = DictationStats()
        stats.record(text: String(repeating: "word ", count: 50), speakingSeconds: 0, at: date(10), calendar: calendar)
        #expect(stats.timeSavedSeconds(typingWordsPerMinute: 0) == 300)
        #expect(stats.timeSavedSeconds(typingWordsPerMinute: 1000) == 12)
    }

    @Test("The last 7 days include today and the six days before")
    func lastWeek() {
        var stats = DictationStats()
        stats.record(text: "a b", speakingSeconds: 1, at: date(3), calendar: calendar)   // 8 days before the 11th
        stats.record(text: "a b c", speakingSeconds: 1, at: date(5), calendar: calendar) // 6 days before
        stats.record(text: "a", speakingSeconds: 1, at: date(11, hour: 23), calendar: calendar)
        #expect(stats.words(in: .week, now: date(11), calendar: calendar) == 4)
    }

    @Test("The streak counts days in a row up to today, or up to yesterday before the first dictation of the day")
    func streak() {
        var stats = DictationStats()
        for day in [4, 6, 7, 8] {
            stats.record(text: "hello", speakingSeconds: 1, at: date(day), calendar: calendar)
        }
        #expect(stats.streakDays(now: date(8), calendar: calendar) == 3)
        #expect(stats.streakDays(now: date(9), calendar: calendar) == 3)
        #expect(stats.streakDays(now: date(10), calendar: calendar) == 0)
    }

    @Test("Survives a round trip through JSON")
    func codable() throws {
        var stats = DictationStats()
        stats.record(text: "hello world", speakingSeconds: 1, at: date(10), calendar: calendar)
        let decoded = try JSONDecoder().decode(DictationStats.self, from: JSONEncoder().encode(stats))
        #expect(decoded == stats)
    }
}
