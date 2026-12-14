import Foundation

/// A note's title, preview and file name from its text (#199, D-106): the first line is the title, in the list and in
/// the file name, which keeps the date and time the note got when it was made.
extension VoiceNote {
    public static let previewLength = 140

    /// The first line without Markdown's heading, list, quote and emphasis signs; "Note" when it is empty.
    public static func title(ofText text: String) -> String {
        let line = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let plain = plainLine(line)
        return plain.isEmpty ? defaultTitle : plain
    }

    /// The text after the first line, without Markdown signs, on one line, cut at a word boundary.
    public static func preview(ofText text: String, length: Int = previewLength) -> String {
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count > 1 else { return "" }
        let rest = parts[1].split(whereSeparator: \.isNewline).map { plainLine(String($0)) }.filter { !$0.isEmpty }
        let joined = rest.joined(separator: " ")
        guard joined.count > length else { return joined }
        let head = String(joined.prefix(length))
        guard let space = head.lastIndex(of: " ") else { return head }
        return String(head[..<space]).trimmingCharacters(in: .whitespaces)
    }

    /// Whether a note's file name already holds its first line (a ` 2` added for a taken name counts as the same).
    public static func titleMatches(fileName: String, text: String) -> Bool {
        guard let parsed = parse(fileName: fileName) else { return false }
        var wanted = clean(title(ofText: text))
        if wanted.isEmpty { wanted = defaultTitle }
        if parsed.title == wanted { return true }
        let numbered = parsed.title.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
        return numbered == wanted && numbered != parsed.title
    }

    /// The name a note's file gets for a new title: its date and time kept, ` <number>` above 1. Nil for a name that
    /// isn't a note's.
    public static func fileName(keepingDateOf fileName: String, title: String, number: Int) -> String? {
        guard isNoteName(fileName) else { return nil }
        let stamp = fileName.prefix(16)
        var cleaned = clean(Self.title(ofText: title))
        if cleaned.isEmpty { cleaned = defaultTitle }
        return "\(stamp) \(cleaned)\(number > 1 ? " \(number)" : "").md"
    }

    /// A voice note's text with its title as the first line, unless the text already starts with it.
    public static func withTitleLine(_ title: String, text: String) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, Self.title(ofText: text) != title else { return text }
        return "\(title)\n\n\(text)"
    }

    /// One line without Markdown's block signs at its start, emphasis signs and link targets.
    static func plainLine(_ line: String) -> String {
        var plain = line.trimmingCharacters(in: .whitespaces)
        plain = plain.replacingOccurrences(of: #"^(#{1,6}(\s+|$)|[-*+]\s+|\d+[.)]\s+|>\s*)+"#, with: "",
                                           options: .regularExpression)
        plain = plain.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        plain = plain.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression)
        return plain.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}
