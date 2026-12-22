import Foundation
import Testing
@testable import MurmeliKit

/// #290 (D-152)
struct WordChartTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return calendar
    }

    private func days(_ count: Int, until year: Int, _ month: Int, _ day: Int, every step: Int = 1) -> [Date] {
        let last = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        return (0..<count).reversed().map { calendar.date(byAdding: .day, value: -$0 * step, to: last)! }
    }

    @Test("The scale's top is a round number at or above the highest bar", arguments: [
        (0, [0, 5, 10]), (1, [0, 5, 10]), (10, [0, 5, 10]), (11, [0, 10, 20]), (61, [0, 40, 80]), (99, [0, 50, 100]),
        (100, [0, 50, 100]), (101, [0, 100, 200]), (1_234, [0, 1_000, 2_000]), (87_000, [0, 50_000, 100_000]),
    ])
    func scale(highest: Int, expected: [Int]) {
        #expect(WordChart.scale(highest: highest) == expected)
    }

    @Test("A number near the largest one doesn't overflow")
    func largest() {
        let scale = WordChart.scale(highest: .max)
        #expect(scale.last == .max)
        #expect(scale.count == 3)
    }

    @Test("Seven days: every weekday, today last")
    func week() {
        #expect(WordChart.labels(for: days(7, until: 2026, 12, 22), calendar: calendar)
            == [(0..<7).map { .init(bar: $0, kind: .weekday) }])
    }

    @Test("Thirty days: every seventh day, today last")
    func month() {
        let labels = WordChart.labels(for: days(30, until: 2026, 12, 22), calendar: calendar)
        #expect(labels.first == [1, 8, 15, 22, 29].map { .init(bar: $0, kind: .day) })
    }

    @Test("A year: the first of each month, fewer when they don't fit")
    func year() {
        let dates = days(365, until: 2026, 12, 22)
        let labels = WordChart.labels(for: dates, calendar: calendar)
        #expect(labels[0].count == 12)
        for label in labels[0] { #expect(calendar.component(.day, from: dates[label.bar]) == 1) }
        #expect(labels[0].allSatisfy { $0.kind == .month }, "no month is there twice")
        #expect(labels[1].map { calendar.component(.month, from: dates[$0.bar]) } == [1, 3, 5, 7, 9, 11])
    }

    @Test("Several years in weeks: January says its year")
    func years() {
        let dates = days(160, until: 2026, 12, 22, every: 7)
        let labels = WordChart.labels(for: dates, calendar: calendar)
        let named = labels[0].filter { $0.kind == .year }.map { calendar.component(.year, from: dates[$0.bar]) }
        #expect(named == [2024, 2025, 2026])
        #expect(labels[4].allSatisfy { $0.kind == .year })
        #expect(labels[4].count == 3)
    }

    @Test("Nothing to draw has no labels")
    func empty() { #expect(WordChart.labels(for: [], calendar: calendar).isEmpty) }

    @Test("Labels are pushed in at the ends and refused when they come too close")
    func placed() {
        #expect(WordChart.placed(centers: [5, 50, 95], widths: [20, 20, 20], in: 100, gap: 6) == [0, 40, 80])
        #expect(WordChart.placed(centers: [20, 40], widths: [20, 20], in: 100, gap: 6) == nil)
        #expect(WordChart.placed(centers: [5], widths: [120], in: 100, gap: 6) == nil)
        #expect(WordChart.placed(centers: [], widths: [], in: 100, gap: 6) == [])
    }
}
