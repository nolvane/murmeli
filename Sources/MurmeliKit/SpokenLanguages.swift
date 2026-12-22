import Foundation
import NaturalLanguage

/// The alphabet a language is written in. The speech model can be held to one alphabet,
/// not to one language, so this is as far as limiting it goes.
public enum SpeechScript: Sendable {
    case latin
    case cyrillic
    case greek
}

/// The languages the speech model understands, as language codes. Swiss German (`de-CH`) is German
/// with Swiss spelling: the model hears no difference between dialect and Standard German, so the
/// spelling follows the language you pick.
public enum SpeechLanguages {
    public static let swissGerman = "de-CH"

    /// The 25 languages of Parakeet TDT v3, plus Swiss German.
    public static let all: [String] = [
        "de", swissGerman, "en", "fr", "it", "es", "pt", "nl", "da", "sv", "fi", "et", "lv", "lt",
        "pl", "cs", "sk", "sl", "hr", "hu", "ro", "mt", "el", "bg", "ru", "uk",
    ]

    public struct Named: Equatable, Sendable {
        public let code: String
        public let name: String
    }

    /// The languages "Add language" offers, sorted by name: German once (its spelling is chosen in its
    /// row), none already chosen. Each name is looked up once; the menu showed the pane slowly when it
    /// looked names up in every comparison (#59).
    public static func addable(chosen: [String], name: (String) -> String) -> [Named] {
        let bases = Set(chosen.map(baseCode))
        return all
            .filter { $0 != swissGerman && !bases.contains(baseCode($0)) }
            .map { Named(code: $0, name: name($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// "de" for "de-CH".
    public static func baseCode(_ code: String) -> String {
        String(code.prefix { $0 != "-" && $0 != "_" }).lowercased()
    }

    public static func script(of code: String) -> SpeechScript {
        switch baseCode(code) {
        case "bg", "ru", "uk": return .cyrillic
        case "el": return .greek
        default: return .latin
        }
    }

    /// The alphabet all the given languages share, `nil` when they mix alphabets or none are given.
    public static func commonScript(of codes: [String]) -> SpeechScript? {
        let scripts = Set(codes.map(script(of:)))
        return scripts.count == 1 ? scripts.first : nil
    }

    /// A first choice from the languages set in macOS: those the model knows, German as Swiss German
    /// when the Mac is set to Switzerland.
    public static func defaults(preferredLanguages: [String], regionCode: String?) -> [String] {
        var result: [String] = []
        for identifier in preferredLanguages {
            let base = baseCode(identifier)
            var code = base
            if base == "de" {
                let region = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).dropFirst().last.map(String.init)
                if (region ?? regionCode)?.uppercased() == "CH" { code = swissGerman }
            }
            guard all.contains(code), !result.contains(where: { baseCode($0) == base }) else { continue }
            result.append(code)
        }
        return result
    }

    /// The spoken languages at launch (D-24): a saved list wins; otherwise the Mac's languages, for a new
    /// installation as for an update from 1.0.0 that never saved them, saved once. Codes the model does not
    /// know are dropped.
    public static func initial(stored: [String]?, isFirstLaunch: Bool, preferredLanguages: [String],
                               regionCode: String?) -> SettingDefault.Resolved<[String]> {
        let mac = defaults(preferredLanguages: preferredLanguages, regionCode: regionCode)
        let resolved = SettingDefault.resolve(stored: stored, isFirstLaunch: isFirstLaunch, legacy: { mac },
                                              current: mac)
        return SettingDefault.Resolved(value: resolved.value.filter { all.contains($0) }, save: resolved.save)
    }
}

/// How often you dictate in each language (counts only), so a single word is written in the
/// language you use most rather than in whatever the few letters look like.
public struct LanguageUsage: Codable, Equatable, Sendable {
    /// Dictations per base language code.
    public private(set) var counts: [String: Int] = [:]

    public init(counts: [String: Int] = [:]) {
        self.counts = counts
    }

    public mutating func record(_ code: String) {
        counts[SpeechLanguages.baseCode(code), default: 0] += 1
    }

    public var total: Int { counts.values.reduce(0, +) }

    /// The most used of the given languages (any language when the list is empty).
    public func mostUsed(among codes: [String] = []) -> String? {
        relevant(codes).max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }

    /// Share of dictations per language, between 0 and 1.
    public func shares(among codes: [String] = []) -> [String: Double] {
        let counts = relevant(codes)
        let total = Double(counts.values.reduce(0, +))
        guard total > 0 else { return [:] }
        return counts.mapValues { Double($0) / total }
    }

    private func relevant(_ codes: [String]) -> [String: Int] {
        let bases = Set(codes.map(SpeechLanguages.baseCode))
        return bases.isEmpty ? counts : counts.filter { bases.contains($0.key) }
    }
}

/// Works out the language of a transcript, limited to the languages you speak.
public enum LanguageGuess {
    /// Below this many words the text says too little; the language you use most wins.
    public static let minimumWords = 4

    public struct Result: Equatable, Sendable {
        /// Base language code, `nil` when nothing can be said.
        public let language: String?
        /// True when the text itself decided, false when it fell back to your most used language.
        public let fromText: Bool
    }

    public static func detect(_ text: String, among codes: [String], usage: LanguageUsage) -> Result {
        let bases = Array(Set(codes.map(SpeechLanguages.baseCode))).sorted()
        if bases.count == 1 { return Result(language: bases[0], fromText: false) }
        let mostUsed = usage.mostUsed(among: bases)
        if DictationStats.wordCount(of: text) < minimumWords {
            if let mostUsed { return Result(language: mostUsed, fromText: false) }
        }

        let recognizer = NLLanguageRecognizer()
        if !bases.isEmpty {
            recognizer.languageConstraints = bases.map { NLLanguage(rawValue: $0) }
        }
        // Lean towards the languages you use most, but never rule the others out.
        let shares = usage.shares(among: bases)
        if !shares.isEmpty {
            let floor = 0.05
            let weights = (bases.isEmpty ? Array(shares.keys) : bases).map { ($0, max(floor, shares[$0] ?? 0)) }
            let sum = weights.reduce(0) { $0 + $1.1 }
            recognizer.languageHints = Dictionary(uniqueKeysWithValues: weights.map {
                (NLLanguage(rawValue: $0.0), $0.1 / sum)
            })
        }
        recognizer.processString(text)
        if let language = recognizer.dominantLanguage?.rawValue {
            return Result(language: SpeechLanguages.baseCode(language), fromText: true)
        }
        return Result(language: mostUsed, fromText: false)
    }
}

/// The language a very short dictation is most likely in, for giving the speech model context.
///
/// A word or two is too little for the model to tell the language: on its own it often hears German
/// "Nein" as English "nine". Played after a sentence in your main language it gets it right, but an
/// English "got it" then tends to turn German. So this only answers when the bet is good: you speak
/// one language, or one language makes up most of your dictations.
public enum SpeechContext {
    /// At least this many dictations with a clear language before your habits count.
    public static let minimumDictations = 10
    /// The share your most used language needs.
    public static let minimumShare = 0.6

    public static func language(among codes: [String], usage: LanguageUsage) -> String? {
        let bases = Array(Set(codes.map(SpeechLanguages.baseCode)))
        if bases.count == 1 { return bases[0] }
        let counted = usage.shares(among: bases)
        let total = bases.isEmpty ? usage.total : bases.reduce(0) { $0 + (usage.counts[$1] ?? 0) }
        guard total >= minimumDictations,
              let top = usage.mostUsed(among: bases), let share = counted[top], share >= minimumShare
        else { return nil }
        return top
    }

    /// Whether a short clip is first transcribed without the context sentence (#114, D-88): when English is one of
    /// your spoken languages and the context is another language, the sentence turns English terms into that
    /// language ("History als File" became "History als Pfeil"). Only a result of `plainMinimumWords` or more is
    /// kept; one or two words go through the context sentence as before, because "Ja" alone comes out as "Yeah".
    public static func plainFirst(among codes: [String], context: String?) -> Bool {
        guard let context, SpeechLanguages.baseCode(context) != "en" else { return false }
        return codes.contains { SpeechLanguages.baseCode($0) == "en" }
    }

    /// The fewest words a plain result needs to be kept instead of the one with the context sentence.
    public static let plainMinimumWords = 3

    /// Whether a plain result has enough words to be kept (#114, D-88).
    public static func keepsPlain(_ text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }.count >= plainMinimumWords
    }
}

/// Swiss spelling: "ss" for "ß", and an apostrophe between thousands (30'000).
public enum SwissSpelling {
    // 1 to 3 digits, then groups of a dot and three digits; not part of a date, time or longer number.
    private static let thousands = try? NSRegularExpression(
        pattern: "(?<![\\d.,'])\\d{1,3}(?:\\.\\d{3})+(?!\\d|\\.\\d)")

    public static func apply(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ẞ", with: "SS")
        guard let thousands else { return result }
        let matches = thousands.matches(in: result, range: NSRange(result.startIndex..., in: result))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result), !isIPAddress(result[range]) else { continue }
            result.replaceSubrange(range, with: result[range].replacingOccurrences(of: ".", with: "'"))
        }
        return result
    }

    /// Four groups of at most 255 ("192.168.100.200", #279).
    private static func isIPAddress(_ text: Substring) -> Bool {
        let groups = text.split(separator: ".")
        // No group of an address starts with a zero: "1.250.000.000" is a number.
        return groups.count == 4 && groups.allSatisfy { !($0.count > 1 && $0.hasPrefix("0")) && (Int($0) ?? 256) <= 255 }
    }
}
