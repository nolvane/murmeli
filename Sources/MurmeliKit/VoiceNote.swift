import Foundation

/// A voice note's file (#85, D-42): `2026-12-07 14.32 Call the garage.md` in the folder you chose, holding only
/// the text. The date and time come first so Finder sorts notes by time.
public enum VoiceNote {
    public static let maxTitleLength = 60
    static let fallbackLength = 50
    /// When nothing usable is left of a title.
    public static let defaultTitle = "Note"

    /// The file name for a note started at `date`; `number` above 1 is added when the name is taken.
    public static func fileName(date: Date, title: String, number: Int, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let stamp = String(format: "%04d-%02d-%02d %02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                           parts.hour ?? 0, parts.minute ?? 0)
        var cleaned = clean(title)
        if cleaned.isEmpty { cleaned = defaultTitle }
        let suffix = number > 1 ? " \(number)" : ""
        return "\(stamp) \(cleaned)\(suffix).md"
    }

    /// The same file name with ` 2`, ` 3` and so on before its ending, for a name that is taken; 1 is the name itself.
    public static func numbered(_ url: URL, _ number: Int) -> URL {
        guard number > 1 else { return url }
        let name = "\(url.deletingPathExtension().lastPathComponent) \(number)"
        let next = url.deletingLastPathComponent().appendingPathComponent(name)
        return url.pathExtension.isEmpty ? next : next.appendingPathExtension(url.pathExtension)
    }

    /// The first words of the note, cut at a word boundary, without the punctuation it was cut at.
    public static func fallbackTitle(from text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        // The first sentence part: up to a comma, a period or another sentence end.
        let part = firstLine.split(whereSeparator: { ".,;:!?".contains($0) }).first.map(String.init) ?? firstLine
        return cut(part.trimmingCharacters(in: .whitespaces), to: fallbackLength)
    }

    /// Whether a file name looks like a note's: `YYYY-MM-DD HH.MM <title>.md`.
    public static func isNoteName(_ name: String) -> Bool {
        name.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}\.\d{2} .+\.md$"#, options: .regularExpression) != nil
    }

    /// The newest note: among the note names, the one created last (names of one minute sort by title).
    public static func newest(_ files: [(name: String, created: Date)]) -> String? {
        files.filter { isNoteName($0.name) }.max { $0.created < $1.created }?.name
    }

    /// A note in the main window's list (#118, D-54), from its file name; the row's title and preview come from the
    /// file's start (#199, D-106).
    public struct Listed: Equatable, Sendable {
        public let fileName: String
        public let date: Date
        public let title: String
    }

    /// The date, time and title a note's file name holds (the reverse of `fileName`), `nil` for other names.
    public static func parse(fileName: String, calendar: Calendar = .current) -> (date: Date, title: String)? {
        guard isNoteName(fileName) else { return nil }
        let stamp = fileName.prefix(16) // "2026-12-07 14.12"
        let numbers = stamp.split(whereSeparator: { "- .".contains($0) }).compactMap { Int($0) }
        guard numbers.count == 5 else { return nil }
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute) =
            (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4])
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts) else { return nil }
        let title = fileName.dropFirst(17).dropLast(3) // after "… 14.12 ", without ".md"
        return (date, String(title))
    }

    /// Whether the notes list shows a file of this name: the one rule for what is a note of Murmeli's, also for what a move of
    /// the folder takes along (#285, D-148).
    public static func isListed(_ name: String) -> Bool { parse(fileName: name) != nil }

    /// The notes among `files`, newest first: by the time in the name, then the file created last, then by name.
    public static func listed(_ files: [(name: String, created: Date)], calendar: Calendar = .current) -> [Listed] {
        files.compactMap { file -> (Listed, Date)? in
            guard let note = parse(fileName: file.name, calendar: calendar) else { return nil }
            return (Listed(fileName: file.name, date: note.date, title: note.title), file.created)
        }
        .sorted { a, b in
            if a.0.date != b.0.date { return a.0.date > b.0.date }
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.fileName > b.0.fileName
        }
        .map(\.0)
    }

    /// What the file holds: the text, ending with one line break.
    /// The file's text: the note ending with exactly one line break (#147, AC8).
    public static func content(_ text: String) -> String {
        var text = text
        while text.hasSuffix("\n") { text.removeLast() }
        return text + "\n"
    }

    /// Without the characters file names can't hold or hide (`/ : \ * ? " < > |`, line breaks, leading dots),
    /// spaces collapsed, cut at a word boundary.
    static func clean(_ title: String) -> String {
        let forbidden = Set("/:\\*?\"<>|")
        var text = String(title.map { $0.isNewline ? " " : $0 }.filter { !forbidden.contains($0) })
        text = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        while text.hasPrefix(".") { text.removeFirst() }
        return cut(text.trimmingCharacters(in: .whitespaces), to: maxTitleLength)
    }

    private static func cut(_ text: String, to length: Int) -> String {
        guard text.count > length else { return text }
        let head = String(text.prefix(length))
        guard let space = head.lastIndex(of: " ") else { return head }
        return String(head[..<space]).trimmingCharacters(in: .whitespaces)
    }
}
