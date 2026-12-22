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
        return applyLists(result)
    }

    /// Numbered lists (#120, D-64): said on their own, between pauses, longest first.
    static let listStarts = [
        "nummerierte Liste", "numbered list", "liste numérotée", "liste numéroté", "elenco numerato", "lista numerada",
    ]
    /// Ordinals 1 to 10 per language; the model writes some as "1." itself.
    static let ordinals: [[String]] = [
        ["erstens", "zweitens", "drittens", "viertens", "fünftens", "sechstens", "siebtens", "achtens", "neuntens",
         "zehntens"],
        ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"],
        ["premièrement", "deuxièmement", "troisièmement", "quatrièmement", "cinquièmement", "sixièmement",
         "septièmement", "huitièmement", "neuvièmement", "dixièmement"],
        ["primo", "secondo", "terzo", "quarto", "quinto", "sesto", "settimo", "ottavo", "nono", "decimo"],
        ["primero", "segundo", "tercero", "cuarto", "quinto", "sexto", "séptimo", "octavo", "noveno", "décimo"],
    ]

    /// A start phrase said on its own, then ordinals at the start of each part ("Nummerierte Liste: 1. Brot,
    /// zweitens Milch"), become one line per item, "1. ", "2. ", until a paragraph break or the end. Without the
    /// start phrase ordinals stay a sentence (D-14), and so does a start phrase not followed by an ordinal.
    static func applyLists(_ text: String) -> String {
        let starts = listStarts.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "\\s+") }
        let pattern = "(?:^|(?<=[.!?:\\n]))[ \\t]*(?:" + starts.joined(separator: "|") + ")[ \\t]*[.,:;]+[ \\t]*"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return text }
        let end = text[range.upperBound...].range(of: "\n\n")?.lowerBound ?? text.endIndex
        let body = String(text[range.upperBound..<end])
        guard let items = listItems(body) else { return text }
        var before = String(text[..<range.lowerBound])
        while before.last?.isWhitespace == true { before.removeLast() }
        let list = items.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        let rest = applyLists(String(text[end...]))
        return (before.isEmpty ? "" : before + "\n") + list + rest
    }

    /// The items of a list body, split at ordinals that start a part; nil when it doesn't start with one.
    private static func listItems(_ body: String) -> [String]? {
        // Italian "secondo me" is an opinion, not the second item (#278).
        let words = ordinals.flatMap { $0 }.sorted { $0.count > $1.count }.map {
            NSRegularExpression.escapedPattern(for: $0)
                + ($0 == "secondo" ? "(?![ \\t]+(?:me|te|lui|lei|noi|voi|loro)(?![\\p{L}]))" : "")
        }
        let marker = "(?:^|(?<=[.,;:])[ \\t]+)(?:" + words.joined(separator: "|") + "|\\d{1,2}\\.)(?![\\p{L}\\p{N}])[ \\t]*[,:]?[ \\t]*"
        guard let regex = try? NSRegularExpression(pattern: marker, options: [.caseInsensitive]) else { return nil }
        let ns = body as NSString
        let matches = regex.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard let first = matches.first, first.range.location == 0 else { return nil }
        // A number the model wrote ("1.") marks an item only as the next one in order, so a date stays ("bis
        // Freitag, 12. Juni").
        var markers: [NSTextCheckingResult] = []
        for match in matches {
            let marker = ns.substring(with: match.range).trimmingCharacters(in: .whitespaces)
            if let digits = Int(marker.prefix { $0.isNumber }), marker.first?.isNumber == true,
               digits != markers.count + 1 { continue }
            markers.append(match)
        }
        var items: [String] = []
        for (index, match) in markers.enumerated() {
            let start = match.range.location + match.range.length
            let stop = index + 1 < markers.count ? markers[index + 1].range.location : ns.length
            var item = ns.substring(with: NSRange(location: start, length: max(0, stop - start)))
                .trimmingCharacters(in: .whitespaces)
            while let last = item.last, ".,;:".contains(last) { item.removeLast() }
            guard let letter = item.first else { continue }
            // "iPhone" keeps its small i.
            if !item.dropFirst().prefix(1).contains(where: \.isUppercase) {
                item.replaceSubrange(item.startIndex...item.startIndex, with: String(letter).uppercased())
            }
            items.append(item)
        }
        return items.isEmpty ? nil : items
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
            if isOrdinaryWord(spoken, before: text[..<range.lowerBound], after: text[range.upperBound...]) { continue }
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

    /// Body parts next to which "colon" is one too ("the skin, colon, liver and lungs", #278, D-141).
    static let organs: Set<String> = [
        "abdomen", "bladder", "bowel", "duodenum", "esophagus", "gallbladder", "intestine", "intestines", "kidney", "kidneys",
        "liver", "lung", "lungs", "pancreas", "prostate", "rectum", "skin", "spleen", "stomach",
    ]

    /// Whether a sign word is an ordinary word by its neighbours: "colon" next to a body part, Spanish "coma" (eat) with
    /// "por favor".
    static func isOrdinaryWord(_ spoken: String, before: Substring, after: Substring) -> Bool {
        let next = after.drop { !$0.isLetter }
        switch spoken {
        case "colon":
            let last = before.split(whereSeparator: { !$0.isLetter }).last.map { $0.lowercased() } ?? ""
            return organs.contains(last) || organs.contains(next.prefix { $0.isLetter }.lowercased())
        case "coma":
            return next.lowercased().hasPrefix("por favor")
        default:
            return false
        }
    }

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
