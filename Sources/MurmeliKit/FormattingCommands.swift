import Foundation
import NaturalLanguage

/// Spoken line and paragraph breaks in the five interface languages ("neuer Absatz", "new line").
///
/// A command counts only when it is said on its own, between pauses: the model then puts punctuation
/// around it ("Danke. Neuer Absatz. Bis morgen."). "Die neue Zeile in der Tabelle" stays as it is.
public enum FormattingCommands {
    static let lineBreak = [
        "neue Zeile", "new line", "next line", "nouvelle ligne", "à la ligne", "nuova riga", "a capo",
        "nueva línea",
    ]
    static let paragraphBreak = [
        "neuer Absatz", "neuen Absatz", "new paragraph", "nouveau paragraphe", "nuovo paragrafo",
        "nuevo párrafo", "punto y aparte",
    ]

    /// Spoken punctuation (#120, D-63), longest first so "Fragezeichen" and "point d'interrogation" win over
    /// "Punkt" and "point". The Spanish question and exclamation also open the sentence with ¿ or ¡.
    static let signs: [(phrase: String, sign: Character)] = [
        ("Komma", ","), ("Punkt", "."), ("Fragezeichen", "?"), ("Ausrufezeichen", "!"), ("Doppelpunkt", ":"),
        ("comma", ","), ("period", "."), ("full stop", "."), ("question mark", "?"), ("exclamation mark", "!"),
        ("exclamation point", "!"), ("colon", ":"),
        ("virgule", ","), ("point", "."), ("point d'interrogation", "?"), ("point d'exclamation", "!"),
        ("deux-points", ":"), ("deux points", ":"),
        ("virgola", ","), ("punto", "."), ("punto interrogativo", "?"), ("punto esclamativo", "!"), ("due punti", ":"),
        ("coma", ","), ("signo de interrogación", "?"), ("signo de exclamación", "!"), ("dos puntos", ":"),
    ].sorted { $0.0.count > $1.0.count }
    static let spanishOpening: [String: Character] = ["signo de interrogación": "¿", "signo de exclamación": "¡"]

    public static func apply(_ text: String) -> String {
        var result = applySigns(text)
        // Paragraphs first, so "neuer Absatz" is never half-matched by something shorter.
        for phrase in paragraphBreak { result = replace(phrase, with: "\n\n", in: result) }
        for phrase in lineBreak { result = replace(phrase, with: "\n", in: result) }
        return result
    }

    /// A sign said on its own, between pauses: the model wrote the word with its own punctuation around it
    /// ("Hallo? Komma, wie geht es dir? Fragezeichen."). Its sign before the word gives way to the spoken one, so
    /// there is only one; a space the model put before its own sign (French "vas-tu ?") stays before ? ! and :.
    /// The word without punctuation around it ("das Komma im Satz", "um Punkt 8", "utils punto py") stays.
    /// Built once: the model's sign or the start, the sign word, its own sign or the end.
    private static let signPattern: NSRegularExpression? = {
        let phrases = signs.map { entry in
            entry.phrase.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "\\s+").replacingOccurrences(of: "'", with: "['’]")
        }
        let pattern = "(?:^|([ \\t\\u00A0\\u202F]?)([.!?,;:]+))[ \\t]*(" + phrases.joined(separator: "|")
            + ")(?![\\p{L}\\p{N}])[ \\t]*(?:[.,;:!?]+[ \\t]*|$)"
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func applySigns(_ text: String) -> String {
        guard let regex = signPattern else { return text }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType])
        tagger.string = text
        let language = NLLanguageRecognizer.dominantLanguage(for: text)
        let german = language == .german
        var result = text
        for (number, match) in matches.enumerated().reversed() {
            guard let range = Range(match.range, in: text), let spokenRange = Range(match.range(at: 3), in: text)
            else { continue }
            let spoken = text[spokenRange].lowercased().replacingOccurrences(of: "’", with: "'")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard let entry = signs.first(where: { $0.phrase.lowercased() == spoken }) else { continue }
            // French "point" is an English word too ("Point, set, match.").
            if spoken == "point", language == .english { continue }
            if isWord(before: match.range.location, in: text) || followsAsWord(after: range.upperBound, in: text,
                                                                             sign: entry.sign) { continue }
            let spaceBefore = Range(match.range(at: 1), in: text).map { String(text[$0]) } ?? ""
            let sign = entry.sign
            var replacement = ("?!:".contains(sign) ? spaceBefore : "") + String(sign)
            let rest = text[range.upperBound...]
            if let next = rest.first, !next.isNewline { replacement += " " }
            let head = result[..<range.lowerBound], tail = result[range.upperBound...]
            var nextWord = String(tail)
            if let first = nextWord.firstIndex(where: { $0.isLetter }), nextWord[..<first].allSatisfy({ "¿¡\"«„“‘(".contains($0) }) {
                if ".?!".contains(sign) {
                    nextWord.replaceSubrange(first...first, with: nextWord[first].uppercased())
                } else if sign == ",", !keepsCapital(at: range.upperBound, in: text, tagger: tagger, german: german) {
                    nextWord.replaceSubrange(first...first, with: nextWord[first].lowercased())
                }
            }
            var before = String(head)
            // The opening sign goes at the sentence start, never before an earlier match (its indices must hold).
            if let opening = spanishOpening[entry.phrase] {
                let limit = number > 0 ? Range(matches[number - 1].range, in: text)?.upperBound ?? before.startIndex
                    : before.startIndex
                let start = before[limit...].lastIndex(where: { ".!?\n".contains($0) }).map { before.index(after: $0) }
                    ?? limit
                if !before[start...].contains(opening),
                   let letter = before[start...].firstIndex(where: { !$0.isWhitespace }) {
                    before.insert(opening, at: letter)
                }
            }
            result = before + replacement + nextWord
        }
        return result
    }

    /// Whether the word after a spoken comma keeps its capital: a polite form (whatever language was detected), "I",
    /// an acronym, a name, and in German anything but a pronoun, adverb, verb, conjunction, article or preposition
    /// (nouns keep theirs). A colon keeps the case as the model wrote it (a full sentence after it starts with a
    /// capital).
    private static func keepsCapital(at index: String.Index, in text: String, tagger: NLTagger, german: Bool) -> Bool {
        guard let first = text[index...].firstIndex(where: { $0.isLetter }) else { return true }
        let end = text[first...].firstIndex(where: { !$0.isLetter }) ?? text.endIndex
        let word = text[first..<end]
        if ["I", "Sie", "Ihnen", "Ihr", "Ihre", "Ihrer", "Ihren", "Ihrem", "Ihres", "Lei", "Usted", "Ustedes", "Vous"]
            .contains(String(word)) || (word.count > 1 && word.allSatisfy(\.isUppercase)) { return true }
        let name = tagger.tag(at: first, unit: .word, scheme: .nameType).0
        if [.personalName, .placeName, .organizationName].contains(name) { return true }
        let lowered: Set<NLTag> = [.pronoun, .adverb, .verb, .conjunction, .determiner, .preposition]
        if german, let kind = tagger.tag(at: first, unit: .word, scheme: .lexicalClass).0, !lowered.contains(kind) {
            return true
        }
        return false
    }

    /// Words that show the sign word is part of an enumeration, not a command ("Komma, Punkt und Strich",
    /// "intestine, colon, and rectum"), and file extensions after a spoken "Punkt" with pauses ("config. Punkt. Yaml",
    /// which the developer style rebuilds as config.yaml, D-47).
    static let listWords: Set<String> = ["and", "or", "und", "oder", "et", "ou", "e", "o", "y"]
    static let extensions: Set<String> = [
        "py", "ts", "tsx", "js", "jsx", "json", "yaml", "yml", "md", "txt", "swift", "html", "css", "sh", "toml",
        "csv", "rb", "go", "rs", "java", "kt", "xml", "pdf", "env", "lock", "sql", "c", "h", "cpp", "ini", "log",
        "png", "jpg", "jpeg", "gif", "svg", "php", "vue", "conf", "cfg", "zip", "dart", "cs",
    ]

    /// Whether the word before the anchor is itself a sign word ("Punkt, Punkt, Komma, Strich").
    static func isWord(before location: Int, in text: String) -> Bool {
        let head = (text as NSString).substring(to: location)
        let words = head.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "-" })
        guard let last = words.last?.lowercased() else { return false }
        return signs.contains { $0.phrase.lowercased().split(separator: " ").last.map(String.init) == last }
    }

    /// Whether the next word shows an enumeration or a file extension, or is itself a sign word.
    static func followsAsWord(after index: String.Index, in text: String, sign: Character) -> Bool {
        let rest = text[index...].drop { !$0.isLetter }
        let word = rest.prefix { $0.isLetter }.lowercased()
        guard !word.isEmpty else { return false }
        if listWords.contains(word) { return true }
        if sign == ".", extensions.contains(word) { return true }
        return signs.contains { rest.lowercased().hasPrefix($0.phrase.lowercased())
            && !rest.dropFirst($0.phrase.count).prefix(1).contains(where: \.isLetter) }
    }

    private static func replace(_ phrase: String, with breaks: String, in text: String) -> String {
        let words = phrase.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
        // Start of text, after a sentence end (kept), or after a comma, semicolon or colon (dropped);
        // then the phrase and its own punctuation, up to the next word or the end.
        let pattern = "(?:^|(?<=[.!?])|[,;:])[ \\t]*" + words.joined(separator: "\\s+")
            + "(?![\\p{L}\\p{N}])[ \\t]*(?:[.,;:!?]+[ \\t]*|$)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let start = result.distance(from: result.startIndex, to: range.lowerBound)
            result.replaceSubrange(range, with: breaks)
            let after = result.index(result.startIndex, offsetBy: start + breaks.count)
            if after < result.endIndex {
                result.replaceSubrange(after...after, with: String(result[after]).uppercased())
            }
        }
        return result
    }
}
