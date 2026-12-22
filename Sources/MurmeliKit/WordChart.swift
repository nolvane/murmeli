import Foundation

/// The scale and the labels of the words per day chart (#290, D-152): what is drawn beside and under the bars.
public enum WordChart {
    /// 0, the middle and the top, a round number at or above the highest bar; at least 10, so a quiet period has a scale too.
    public static func scale(highest: Int) -> [Int] {
        var unit = 10
        while true {
            for factor in [1, 2, 3, 4, 5, 6, 8] {
                let (top, overflow) = unit.multipliedReportingOverflow(by: factor)
                if overflow { return [0, highest / 2, highest] }
                if top >= highest { return [0, top / 2, top] }
            }
            let (next, overflow) = unit.multipliedReportingOverflow(by: 10)
            if overflow { return [0, highest / 2, highest] }
            unit = next
        }
    }

    public struct Label: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case weekday, day, month, year }
        /// The bar it stands under.
        public let bar: Int
        public let kind: Kind
        public init(bar: Int, kind: Kind) {
            self.bar = bar
            self.kind = kind
        }
    }

    /// The labels to try, the most first: the first set that fits the width is drawn. A week has every weekday; a month every
    /// seventh day counted back from today; longer periods the months, then every second, third, sixth month and the years.
    public static func labels(for dates: [Date], calendar: Calendar = .current) -> [[Label]] {
        guard let last = dates.indices.last else { return [] }
        if dates.count <= 7 { return [dates.indices.map { Label(bar: $0, kind: .weekday) }] }
        if dates.count <= 31 {
            return [7, 14].map { step in
                stride(from: last, through: 0, by: -step).reversed().map { Label(bar: $0, kind: .day) }
            }
        }
        // The first bar of each month. The first bar of all isn't one: its month may have begun before it.
        var months: [(bar: Int, number: Int)] = []
        var before: Int?
        for (index, date) in dates.enumerated() {
            let parts = calendar.dateComponents([.year, .month], from: date)
            let number = (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
            if let before, number != before { months.append((index, number)) }
            before = number
        }
        // Over more than a year January names its year, so no month is there twice without one.
        let severalYears = (months.last?.number ?? 0) - (months.first?.number ?? 0) > 12
        return [1, 2, 3, 6, 12, 24, 60, 120].map { step in
            months.filter { $0.number % step == 0 }.map {
                Label(bar: $0.bar, kind: step >= 12 || (severalYears && $0.number % 12 == 0) ? .year : .month)
            }
        }
    }

    /// Where the labels start, each centered under its bar and pushed in at the ends; nil when two come closer than `gap`.
    public static func placed(centers: [Double], widths: [Double], in width: Double, gap: Double) -> [Double]? {
        var starts: [Double] = []
        var end = -Double.infinity
        for (center, own) in zip(centers, widths) {
            let start = min(max(center - own / 2, 0), width - own)
            guard start >= 0, start >= end + gap else { return nil }
            starts.append(start)
            end = start + own
        }
        return starts
    }
}
