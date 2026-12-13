import Foundation

/// The sidebar's search over every setting (#181, D-97): a setting matches when every word typed is found in its row
/// title or its section's heading, whatever the case and accents ("worter" finds "Wörter").
public enum SettingsSearch {
    public static func isEmpty(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func matches(_ query: String, _ texts: [String]) -> Bool {
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return false }
        let haystack = texts.map(fold).joined(separator: " ")
        return words.allSatisfy { haystack.contains($0) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
    }
}
