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

    /// What the file holds: the text, ending with one line break.
    public static func content(_ text: String) -> String {
        text.hasSuffix("\n") ? text : text + "\n"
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
