import Foundation
import Testing
@testable import MurmeliKit

@Suite("Long-term statistics", .timeLimit(.minutes(1)))
struct LongTermStatsTests {

    private func calendar(firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Stats with the given words recorded on each day, oldest first.
    private func stats(_ days: [(Date, Int)]) -> DictationStats {
        var stats = DictationStats()
        for (day, words) in days.sorted(by: { $0.0 < $1.0 }) {
            stats.record(text: Array(repeating: "word", count: words).joined(separator: " "),
                         speakingSeconds: 1, at: day, calendar: calendar())
        }
        return stats
    }

    // MARK: - Periods

    @Test("Each period sums the words of its last days including today, rolling")
    func periodSums() {
        let now = date(2026, 6, 30)
        let sample = stats([
            (date(2026, 6, 30), 1),   // today
            (date(2026, 6, 24), 2),   // 6 days before: in the last 7 days
            (date(2026, 6, 23), 4),   // 7 days before: only from 30 days on
            (date(2026, 6, 1), 8),    // 29 days before: in the last 30 days
            (date(2026, 5, 31), 16),  // 30 days before: only in the year
            (date(2026, 4, 1), 32),   // 90 days before: in the year
            (date(2025, 12, 30), 64), // 182 days before: in the year
            (date(2025, 7, 1), 128),  // 364 days before: in the year
        ])
        let c = calendar()
        #expect(sample.words(in: .week, now: now, calendar: c) == 3)
        #expect(sample.words(in: .month, now: now, calendar: c) == 15)
        #expect(sample.words(in: .year, now: now, calendar: c) == 255)
    }

    @Test("All time appears only once there is data older than a year, and counts every word")
    func allTime() {
        let c = calendar()
        let young = stats([(date(2025, 7, 1), 5), (date(2026, 6, 30), 2)])
        #expect(young.availablePeriods(now: date(2026, 6, 30), calendar: c)
                == [.week, .month, .year])

        let old = stats([(date(2025, 6, 30), 5), (date(2026, 6, 30), 2)])
        #expect(old.availablePeriods(now: date(2026, 6, 30), calendar: c)
                == [.week, .month, .year, .allTime])
        #expect(old.words(in: .allTime, now: date(2026, 6, 30), calendar: c) == 7)
        #expect(old.words(in: .year, now: date(2026, 6, 30), calendar: c) == 2)

        // Statistics saved without a start date count from their earliest day with words (#67).
        let saved = """
        {"totalWords":7,"totalDictations":2,"totalSpeakingSeconds":4,\
        "wordsByDay":{"2025-06-30":5,"2026-06-30":2}}
        """
        let withoutSince = try! JSONDecoder().decode(DictationStats.self, from: Data(saved.utf8))
        #expect(withoutSince.availablePeriods(now: date(2026, 6, 30), calendar: c).last == .allTime)
    }

    @Test("Without any dictation, and after a reset, every period is zero")
    func emptyPeriods() {
        let c = calendar()
        for period in StatsPeriod.allCases {
            #expect(DictationStats().words(in: period, now: date(2026, 6, 30), calendar: c) == 0)
        }
    }

    // MARK: - The period before, words per day, faster than typing (#203)

    @Test("The change compares with the same number of days right before the period, in whole percent")
    func changeOnPeriodBefore() {
        let c = calendar()
        let now = date(2026, 6, 30)
        // 7 days: Jun 24 to 30; the 7 days before: Jun 17 to 23.
        let sample = stats([(date(2026, 6, 30), 30), (date(2026, 6, 24), 30), (date(2026, 6, 23), 25),
                            (date(2026, 6, 17), 25), (date(2026, 6, 16), 99)])
        #expect(sample.wordsInPeriodBefore(.week, now: now, calendar: c) == 50)
        #expect(sample.change(in: .week, now: now, calendar: c) == 20)
        // Fewer words: a negative change, rounded to a whole percent.
        let fewer = stats([(date(2026, 6, 30), 2), (date(2026, 6, 20), 3), (date(2026, 6, 1), 1)])
        #expect(fewer.change(in: .week, now: now, calendar: c) == -33)
        // A period before that only partly lies after the first dictation is no comparison.
        let partly = stats([(date(2026, 6, 30), 2), (date(2026, 6, 20), 3)])
        #expect(partly.wordsInPeriodBefore(.week, now: now, calendar: c) == nil)
        #expect(partly.change(in: .week, now: now, calendar: c) == nil)
    }

    @Test("No change without words in the period before, before the first dictation, or for All")
    func noChange() {
        let c = calendar()
        let now = date(2026, 6, 30)
        // The period before had no words although there were dictations earlier: no percentage, never inf or NaN.
        let gap = stats([(date(2026, 6, 30), 10), (date(2026, 5, 1), 10)])
        #expect(gap.wordsInPeriodBefore(.week, now: now, calendar: c) == 0)
        #expect(gap.change(in: .week, now: now, calendar: c) == nil)
        // The period before lies wholly before the first dictation.
        let new = stats([(date(2026, 6, 29), 10), (date(2026, 6, 30), 5)])
        #expect(new.wordsInPeriodBefore(.week, now: now, calendar: c) == nil)
        #expect(new.change(in: .week, now: now, calendar: c) == nil)
        #expect(new.wordsInPeriodBefore(.allTime, now: now, calendar: c) == nil)
        #expect(new.change(in: .allTime, now: now, calendar: c) == nil)
        #expect(DictationStats().change(in: .month, now: now, calendar: c) == nil)
    }

    @Test("Words per day list every day of the period oldest first, days without a dictation as zero")
    func wordsPerDay() {
        let c = calendar()
        let now = date(2026, 6, 30)
        let sample = stats([(date(2026, 6, 30), 4), (date(2026, 6, 28), 2), (date(2026, 6, 1), 9)])
        let week = sample.wordsPerDay(in: .week, now: now, calendar: c)
        #expect(week.count == 7)
        #expect(week.map(\.words) == [0, 0, 0, 0, 2, 0, 4])
        #expect(c.isDate(week.first!.date, inSameDayAs: date(2026, 6, 24)))
        #expect(c.isDate(week.last!.date, inSameDayAs: now))
        #expect(sample.wordsPerDay(in: .month, now: now, calendar: c).count == 30)
        #expect(sample.wordsPerDay(in: .year, now: now, calendar: c).count == 365)
        // All: from the first day on.
        let all = sample.wordsPerDay(in: .allTime, now: now, calendar: c)
        #expect(all.count == 30)
        #expect(all.reduce(0) { $0 + $1.words } == 15)
        #expect(DictationStats().wordsPerDay(in: .allTime, now: now, calendar: c).isEmpty)
    }

    @Test("All time past a year of days shows one bar per week, ending today; shorter periods one per day")
    func weekBars() {
        let c = calendar()
        let now = date(2026, 6, 30)
        let sample = stats([(date(2024, 6, 30), 5), (date(2026, 6, 29), 3), (date(2026, 6, 30), 4)])
        let days = sample.wordsPerDay(in: .allTime, now: now, calendar: c)
        #expect(days.count == 731)
        let bars = sample.wordBars(in: .allTime, now: now, calendar: c)
        #expect(bars.count == 105)
        #expect(bars.last!.words == 7)
        #expect(bars.first!.words == 5)
        #expect(bars.reduce(0) { $0 + $1.words } == 12)
        #expect(sample.wordBars(in: .year, now: now, calendar: c).count == 365)
    }

    @Test("Dictations in a period count the kept days, all time the running total")
    func dictationsInPeriod() {
        let c = calendar()
        let now = date(2026, 6, 30)
        let sample = stats([(date(2026, 6, 30), 4), (date(2026, 6, 28), 2), (date(2026, 6, 1), 9)])
        #expect(sample.dictations(in: .week, now: now, calendar: c) == 2)
        #expect(sample.dictations(in: .allTime, now: now, calendar: c) == 3)
    }

    @Test("Statistics from version 1.x: All counts the running total, the bars show the kept days")
    func legacyAll() throws {
        let c = calendar()
        let saved = """
        {"totalWords":100,"totalDictations":9,"totalSpeakingSeconds":60,\
        "wordsByDay":{"2026-06-29":6,"2026-06-30":4}}
        """
        let legacy = try JSONDecoder().decode(DictationStats.self, from: Data(saved.utf8))
        #expect(legacy.words(in: .allTime, now: date(2026, 6, 30), calendar: c) == 100)
        let bars = legacy.wordsPerDay(in: .allTime, now: date(2026, 6, 30), calendar: c)
        #expect(bars.map(\.words) == [6, 4])
    }

    @Test("How many times faster than typing, from the words a minute and the typing speed")
    func fasterThanTyping() {
        let c = calendar()
        let now = date(2026, 6, 30)
        var sample = DictationStats()
        // 150 words in 60 s: 150 words a minute, at 50 typed: 3 times as fast.
        sample.record(text: Array(repeating: "word", count: 150).joined(separator: " "), speakingSeconds: 60,
                      at: now, calendar: c)
        #expect(sample.timesFasterThanTyping(in: .week, typingWordsPerMinute: 50, now: now, calendar: c) == 3)
        #expect(sample.timesFasterThanTyping(in: .week, typingWordsPerMinute: 60, now: now, calendar: c) == 2.5)
        // Under 10 seconds of speaking there is no speed, so no comparison.
        var short = DictationStats()
        short.record(text: "a few words", speakingSeconds: 2, at: now, calendar: c)
        #expect(short.timesFasterThanTyping(in: .week, typingWordsPerMinute: 60, now: now, calendar: c) == nil)
    }

    // MARK: - Keeping days

    @Test("Days older than 400 days are kept after a new dictation")
    func keepsOldDays() {
        let c = calendar()
        let sample = stats([(date(2025, 1, 15), 4), (date(2026, 6, 30), 1)])
        #expect(sample.wordsByDay["2025-01-15"] == 4)
        #expect(sample.words(in: .allTime, now: date(2026, 6, 30), calendar: c) == 5)
    }

    @Test("Statistics saved by version 1.x load without losing a day, and hold only numbers")
    func decodesSavedStats() throws {
        let saved = """
        {"totalWords":9,"totalDictations":3,"totalSpeakingSeconds":4.5,\
        "wordsByDay":{"2025-01-02":3,"2026-03-10":6},"since":757382400}
        """
        let stats = try JSONDecoder().decode(DictationStats.self, from: Data(saved.utf8))
        #expect(stats.totalWords == 9)
        #expect(stats.totalDictations == 3)
        #expect(stats.totalSpeakingSeconds == 4.5)
        #expect(stats.since == Date(timeIntervalSinceReferenceDate: 757382400))
        #expect(stats.wordsByDay == ["2025-01-02": 3, "2026-03-10": 6])
        #expect(stats.dictationsByDay.isEmpty)
        #expect(stats.speakingSecondsByDay.isEmpty)

        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(stats)) as? [String: Any]
        #expect(Set(encoded.map { Array($0.keys) } ?? [])
                == ["totalWords", "totalDictations", "totalSpeakingSeconds", "wordsByDay", "dictationsByDay",
                    "speakingSecondsByDay", "since"])
        #expect(encoded?.values.allSatisfy { $0 is NSNumber || $0 is [String: NSNumber] } == true)
    }

    // MARK: - Speed and time saved per period (D-34)

    @Test("Words per minute, time saved and active days follow the period")
    func periodSpeed() {
        let c = calendar()
        var stats = DictationStats()
        // 20 days back: 300 words in 300 s (60 per minute); 2 days back: 120 words in 30 s (240 per minute).
        stats.record(text: Array(repeating: "w", count: 300).joined(separator: " "), speakingSeconds: 300,
                     at: date(2026, 6, 10), calendar: c)
        stats.record(text: Array(repeating: "w", count: 120).joined(separator: " "), speakingSeconds: 30,
                     at: date(2026, 6, 28), calendar: c)
        let now = date(2026, 6, 30)
        #expect(stats.wordsPerMinute(in: .week, now: now, calendar: c) == 240)
        #expect(stats.wordsPerMinute(in: .month, now: now, calendar: c) == 76)
        #expect(stats.wordsPerMinute(in: .allTime, now: now, calendar: c) == stats.wordsPerMinute)
        // 120 words typed at 60 per minute take 120 s; spoken in 30 s.
        #expect(stats.timeSavedSeconds(in: .week, typingWordsPerMinute: 60, now: now, calendar: c) == 90)
        // The slow day took as long to speak as to type at 60, so the month saves no more than the week.
        #expect(stats.timeSavedSeconds(in: .month, typingWordsPerMinute: 60, now: now, calendar: c) == 90)
        #expect(stats.activeDays(in: .week, now: now, calendar: c) == 1)
        #expect(stats.activeDays(in: .month, now: now, calendar: c) == 2)
    }

    @Test("A period with too little speaking has no words per minute, and an empty one saves nothing")
    func periodSpeedEmpty() {
        let c = calendar()
        var stats = DictationStats()
        stats.record(text: "one two three", speakingSeconds: 2, at: date(2026, 6, 1), calendar: c)
        let now = date(2026, 6, 30)
        #expect(stats.wordsPerMinute(in: .week, now: now, calendar: c) == nil)
        #expect(stats.wordsPerMinute(in: .month, now: now, calendar: c) == nil)
        #expect(stats.timeSavedSeconds(in: .week, typingWordsPerMinute: 60, now: now, calendar: c) == 0)
        #expect(stats.activeDays(in: .week, now: now, calendar: c) == 0)
    }

    @Test("Days saved before speaking time was kept per day are estimated at the average speed")
    func periodSpeedEstimated() throws {
        // 1.1.0 statistics: 600 words in 300 s over two days, no speaking time per day.
        let saved = """
        {"totalWords":600,"totalDictations":2,"totalSpeakingSeconds":300,\
        "wordsByDay":{"2026-06-20":200,"2026-06-29":400},"since":803563200}
        """
        var stats = try JSONDecoder().decode(DictationStats.self, from: Data(saved.utf8))
        let c = calendar()
        let now = date(2026, 6, 30)
        #expect(stats.speakingSeconds(in: .week, now: now, calendar: c) == 200)
        #expect(stats.wordsPerMinute(in: .week, now: now, calendar: c) == 120)
        // The day of the update also holds words from before it, so it stays an estimate as a whole: 2000
        // words that morning and 100 in 20 s after the update must not read as 2100 words in 20 s.
        stats.record(text: Array(repeating: "w", count: 100).joined(separator: " "), speakingSeconds: 20,
                     at: now, calendar: c)
        let average = 320.0 / 700
        #expect(abs(stats.speakingSeconds(in: .week, now: now, calendar: c) - 500 * average) < 0.001)
        // From the next day on, the counted seconds hold (800 words in 340 s now).
        let tomorrow = date(2026, 7, 1)
        stats.record(text: Array(repeating: "w", count: 100).joined(separator: " "), speakingSeconds: 20,
                     at: tomorrow, calendar: c)
        let week = stats.speakingSeconds(in: .week, now: tomorrow, calendar: c)
        #expect(abs(week - (20 + 500 * 340.0 / 800)) < 0.001)
        #expect(stats.speakingSeconds(in: .allTime, now: tomorrow, calendar: c) == 340)
    }

    @Test("Statistics counted from the very first dictation use the counted seconds from the first day")
    func periodSpeedCountedFromStart() {
        let c = calendar()
        var stats = DictationStats()
        let now = date(2026, 6, 30)
        stats.record(text: Array(repeating: "w", count: 100).joined(separator: " "), speakingSeconds: 50,
                     at: now, calendar: c)
        stats.record(text: Array(repeating: "w", count: 100).joined(separator: " "), speakingSeconds: 10,
                     at: now, calendar: c)
        #expect(stats.speakingSeconds(in: .week, now: now, calendar: c) == 60)
    }

    @Test("Dictations are counted per day, and a dictation without words counts nothing")
    func dictationsPerDay() {
        var stats = DictationStats()
        let c = calendar()
        stats.record(text: "one two", speakingSeconds: 1, at: date(2026, 7, 1), calendar: c)
        stats.record(text: "three", speakingSeconds: 1, at: date(2026, 7, 1, hour: 18), calendar: c)
        stats.record(text: "four", speakingSeconds: 1, at: date(2026, 7, 2), calendar: c)
        stats.record(text: "…", speakingSeconds: 1, at: date(2026, 7, 2), calendar: c)
        #expect(stats.dictationsByDay == ["2026-07-01": 2, "2026-07-02": 1])
        #expect(stats.wordsByDay == ["2026-07-01": 3, "2026-07-02": 1])
    }

    @Test("A heatmap day shows its dictations once they are counted for the whole day")
    func heatmapDictations() throws {
        let c = calendar()
        // A new installation counts from its first dictation on.
        let fresh = stats([(date(2026, 6, 29), 4), (date(2026, 6, 29, hour: 15), 2), (date(2026, 6, 30), 5)])
        let freshMap = StatsHeatmap(stats: fresh, now: date(2026, 6, 30), calendar: c)
        let freshDays = freshMap.columns.flatMap { $0 }.compactMap { $0 }
        #expect(freshDays.first { c.isDate($0.date, inSameDayAs: date(2026, 6, 29)) }?.dictations == 2)
        #expect(freshDays.first { c.isDate($0.date, inSameDayAs: date(2026, 6, 30)) }?.dictations == 1)

        // Statistics from before the update: those days, and the day of the update itself, show words only.
        let saved = """
        {"totalWords":9,"totalDictations":3,"totalSpeakingSeconds":4.5,\
        "wordsByDay":{"2026-06-27":3,"2026-06-28":6},"since":804000000}
        """
        var updated = try JSONDecoder().decode(DictationStats.self, from: Data(saved.utf8))
        updated.record(text: "after the update", speakingSeconds: 1, at: date(2026, 6, 28, hour: 20), calendar: c)
        updated.record(text: "next day", speakingSeconds: 1, at: date(2026, 6, 29), calendar: c)
        let map = StatsHeatmap(stats: updated, now: date(2026, 6, 30), calendar: c)
        let days = map.columns.flatMap { $0 }.compactMap { $0 }
        func day(_ d: Int) -> StatsHeatmap.Day? { days.first { c.isDate($0.date, inSameDayAs: date(2026, 6, d)) } }
        #expect(day(27)?.dictations == nil)
        #expect(day(28)?.dictations == nil)
        #expect(day(28)?.words == 9)
        #expect(day(29)?.dictations == 1)
    }

    // MARK: - Heatmap

    @Test("The heatmap has 53 weeks of 7 days, starting on the calendar's first weekday, ending today")
    func heatmapShape() {
        let now = date(2026, 7, 1) // a Wednesday
        for firstWeekday in [1, 2] {
            let c = calendar(firstWeekday: firstWeekday)
            let map = StatsHeatmap(stats: DictationStats(), now: now, calendar: c)
            #expect(map.columns.count == 53)
            #expect(map.columns.allSatisfy { $0.count == 7 })
            for column in map.columns {
                if let first = column[0] { #expect(c.component(.weekday, from: first.date) == firstWeekday) }
            }
            let last = map.columns[52]
            let todayRow = last.firstIndex { $0.map { c.isDate($0.date, inSameDayAs: now) } ?? false }
            #expect(todayRow != nil)
            // Days after today are left out.
            #expect(last[(todayRow ?? 0) + 1..<7].allSatisfy { $0 == nil })
            #expect(map.columns.flatMap { $0 }.compactMap { $0 }.allSatisfy { $0.date <= now })
        }
    }

    @Test("Days without dictation are level 0, others 1 to 4 by the quarter of the active days they fall in")
    func heatmapLevels() {
        let c = calendar()
        let now = date(2026, 6, 30)
        let sample = stats([
            (date(2026, 6, 26), 10), (date(2026, 6, 27), 20), (date(2026, 6, 28), 30), (date(2026, 6, 29), 400),
        ])
        let map = StatsHeatmap(stats: sample, now: now, calendar: c)
        func level(_ day: Int) -> Int? {
            map.columns.flatMap { $0 }.compactMap { $0 }
                .first { c.isDate($0.date, inSameDayAs: date(2026, 6, day)) }?.level
        }
        #expect([level(26), level(27), level(28), level(29)] == [1, 2, 3, 4])
        #expect(level(30) == 0)
        #expect(map.columns.flatMap { $0 }.compactMap { $0 }.first { c.isDate($0.date, inSameDayAs: date(2026, 6, 29)) }?.words == 400)

        let single = StatsHeatmap(stats: stats([(date(2026, 6, 29), 3)]), now: now, calendar: c)
        #expect(single.columns.flatMap { $0 }.compactMap { $0 }.map(\.level).max() == 4)
    }

    @Test("Without any dictation the heatmap is empty")
    func heatmapEmpty() {
        let map = StatsHeatmap(stats: DictationStats(), now: date(2026, 6, 30), calendar: calendar())
        #expect(map.columns.flatMap { $0 }.compactMap { $0 }.allSatisfy { $0.level == 0 && $0.words == 0 })
    }

    @Test("Month labels sit on the week that holds the month's first day")
    func monthLabels() {
        let c = calendar()
        let map = StatsHeatmap(stats: DictationStats(), now: date(2026, 7, 1), calendar: c)
        #expect(!map.months.isEmpty)
        for month in map.months {
            #expect(c.component(.day, from: month.date) == 1)
            #expect(map.columns[month.column].contains { $0.map { c.isDate($0.date, inSameDayAs: month.date) } ?? false })
        }
        #expect(map.months.last.map { c.component(.month, from: $0.date) } == 7)
    }
}
