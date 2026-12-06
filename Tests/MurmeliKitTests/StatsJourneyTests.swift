import Foundation
import Testing
@testable import MurmeliKit

@Suite("Days with Murmeli and the longest run (#67)", .timeLimit(.minutes(1)))
struct StatsJourneyTests {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func stats(_ days: [Date]) -> DictationStats {
        var stats = DictationStats()
        for day in days.sorted() {
            stats.record(text: "one two", speakingSeconds: 1, at: day, calendar: calendar)
        }
        return stats
    }

    @Test("Before the first dictation there is no first day, no day number and no run")
    func empty() {
        let stats = DictationStats()
        #expect(stats.firstDay(calendar: calendar) == nil)
        #expect(stats.daysUsingMurmeli(now: date(2026, 6, 30), calendar: calendar) == nil)
        #expect(stats.longestStreakDays(now: date(2026, 6, 30), calendar: calendar) == 0)
    }

    @Test("The day of the first dictation is day 1, and the count includes today")
    func dayNumber() {
        let first = date(2026, 6, 10, hour: 23)
        let stats = stats([first])
        #expect(stats.firstDay(calendar: calendar) == calendar.startOfDay(for: first))
        #expect(stats.daysUsingMurmeli(now: date(2026, 6, 10, hour: 23), calendar: calendar) == 1)
        #expect(stats.daysUsingMurmeli(now: date(2026, 6, 11, hour: 0), calendar: calendar) == 2)
        #expect(stats.daysUsingMurmeli(now: date(2026, 7, 9), calendar: calendar) == 30)
    }

    @Test("The longest run is the most days in a row ever, never below the current run")
    func longestRun() {
        // A run of 4 in May, a gap, then the current run of 2 ending yesterday.
        let stats = stats([date(2026, 5, 1), date(2026, 5, 2), date(2026, 5, 3), date(2026, 5, 4),
                           date(2026, 5, 10), date(2026, 6, 28), date(2026, 6, 29)])
        let now = date(2026, 6, 30)
        #expect(stats.streakDays(now: now, calendar: calendar) == 2)
        #expect(stats.longestStreakDays(now: now, calendar: calendar) == 4)

        // Across a month and a year end, and as long as the current run when that is the longest.
        let current = self.stats([date(2025, 12, 30), date(2025, 12, 31), date(2026, 1, 1), date(2026, 1, 2)])
        #expect(current.longestStreakDays(now: date(2026, 1, 2), calendar: calendar) == 4)
        #expect(current.streakDays(now: date(2026, 1, 2), calendar: calendar) == 4)
    }

    @Test("Statistics saved without a start date, or with a later one, start at the earliest day with words")
    func savedWithoutStart() throws {
        let withoutSince = """
        {"totalWords":9,"totalDictations":3,"totalSpeakingSeconds":4.5,\
        "wordsByDay":{"2025-01-02":3,"2026-03-10":6}}
        """
        let old = try JSONDecoder().decode(DictationStats.self, from: Data(withoutSince.utf8))
        #expect(old.firstDay(calendar: calendar) == calendar.startOfDay(for: date(2025, 1, 2)))
        #expect(old.daysUsingMurmeli(now: date(2025, 1, 3), calendar: calendar) == 2)

        // `since` set by a later version on its first dictation, after older days with words.
        var later = old
        later.record(text: "three", speakingSeconds: 1, at: date(2026, 6, 1), calendar: calendar)
        #expect(later.since == date(2026, 6, 1))
        #expect(later.firstDay(calendar: calendar) == calendar.startOfDay(for: date(2025, 1, 2)))
    }

    @Test("After a reset everything starts again from the next dictation")
    func afterReset() {
        var stats = DictationStats()
        #expect(stats.daysUsingMurmeli(now: date(2026, 6, 30), calendar: calendar) == nil)
        stats.record(text: "one", speakingSeconds: 1, at: date(2026, 6, 30), calendar: calendar)
        #expect(stats.daysUsingMurmeli(now: date(2026, 6, 30), calendar: calendar) == 1)
        #expect(stats.longestStreakDays(now: date(2026, 6, 30), calendar: calendar) == 1)
    }
}
