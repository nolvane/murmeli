import Foundation

/// The history written into one Markdown file you choose (#113, D-55): a heading per day with the full date, then
/// per dictation its time and app in bold and its text as a block quote, so the text stays exactly as dictated.
/// The day grouping and the time line are the history view's too, so the file and the window agree.
public enum HistoryExport {
    public struct Day: Equatable, Sendable {
        public let day: Date
        public let entries: [DictationHistory.Entry]
    }

    /// Consecutive entries of one calendar day, in the order given (newest first in the history).
    public static func days(of entries: [DictationHistory.Entry], calendar: Calendar = .current) -> [Day] {
        var days: [Day] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.date)
            if days.last?.day == day {
                days[days.count - 1] = Day(day: day, entries: days[days.count - 1].entries + [entry])
            } else {
                days.append(Day(day: day, entries: [entry]))
            }
        }
        return days
    }

    /// "14:05 · Mail", or the time alone when the app is not known; a translated dictation adds its languages,
    /// "14:05 · Mail · German → English" (D-159).
    public static func details(of entry: DictationHistory.Entry, locale: Locale = .current,
                               calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        let time = entry.date.formatted(style)
        let languages = entry.translation.map {
            "\(languageName($0.from, locale: locale)) → \(languageName($0.to, locale: locale))"
        }
        return [time, entry.appName, languages].compactMap { $0 }.joined(separator: " · ")
    }

    private static func languageName(_ code: String, locale: Locale) -> String {
        let name = locale.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// The full date in the interface language, also for today and yesterday: the file is read later.
    public static func dayTitle(_ day: Date, locale: Locale = .current, calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        return day.formatted(style)
    }

    /// `entries` newest first, as the history keeps them.
    public static func markdown(_ entries: [DictationHistory.Entry], title: String, locale: Locale = .current,
                                calendar: Calendar = .current) -> String {
        var lines = ["# \(title)", ""]
        for group in days(of: entries, calendar: calendar) {
            lines.append(contentsOf: ["## \(dayTitle(group.day, locale: locale, calendar: calendar))", ""])
            for entry in group.entries {
                // `*` and `_` in an app's name would end the bold early.
                let line = details(of: entry, locale: locale, calendar: calendar)
                    .replacingOccurrences(of: "*", with: "\\*").replacingOccurrences(of: "_", with: "\\_")
                lines.append(contentsOf: ["**\(line)**", ""])
                // Every line quoted, an empty one as a bare ">", so headings, lists and paragraphs stay text.
                // Split by characters, so "\r\n" is one line break, not two.
                lines.append(contentsOf: entry.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    .map { $0.isEmpty ? ">" : "> \($0)" })
                lines.append("")
            }
        }
        lines.removeLast() // the file ends with one line break
        return lines.joined(separator: "\n") + "\n"
    }

    /// "Murmeli history 2026-12-10.md"
    public static func fileName(prefix: String, date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%@ %04d-%02d-%02d.md", prefix, parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
