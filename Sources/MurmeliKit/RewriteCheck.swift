import Foundation
import NaturalLanguage

/// Checks a rewritten dictation before it is pasted (D-29, D-30). No prompt made a small model both rewrite
/// boldly and never change a fact, so a result that fails here is dropped and the dictation is pasted as it
/// was. Each rule comes from a real failure of the model test; a false alarm only costs a rewrite.
public enum RewriteCheck {

    public enum Failure: String, Equatable, Sendable {
        /// Nothing, or only whitespace.
        case empty
        /// Thinking, the prompt's tags, Markdown or the whole text in quotes.
        case wrapped
        /// The model refused instead of rewriting ("Non posso scrivere la risposta…").
        case refusal
        /// A number is missing or new ("halb zehn" became "18:30").
        case numberChanged
        /// A condition of the dictation is gone ("only if", "unless", "à condition que"), #57.
        case conditionLost
        /// A warning of the dictation is gone ("Achtung", "careful", "attenzione"), #57.
        case warningLost
        /// A negation of the dictation is gone ("ich komme nicht" became "ich komme"), #279.
        case negationLost
        /// A deadline of the dictation is gone ("entro lunedì" became "a lunedì"), #58.
        case deadlineLost
        /// A name of the dictation is missing.
        case nameMissing
        /// Written in another language.
        case languageChanged
        /// Much longer: something was added, answered or carried out.
        case tooLong
        /// The dictation asked something and the result no longer does (an answer instead of a rewrite).
        case questionLost
        /// An informal or short result asks where the dictation asked nothing ("envoie-le … avant ce soir ?"),
        /// #70. Formal rewrites may turn a request into a polite question ("Könnten Sie …?").
        case questionAdded
        /// An edit names another time of day than the text ("halb zehn" became "zehn"), #78.
        case timeChanged
        /// An edit asked to be more formal still addresses the reader familiarly ("Weisst du"), #78.
        case informalAddress
        /// A dictated numbered list lost lines ("1. Brot" … became one sentence), #120.
        case listLost
        /// A reply to a received message speaks as its sender: it repeats an offer of the message (#119, D-89).
        case senderRole
    }

    /// Below this many words the language of the result is not judged.
    static let minimumWordsForLanguage = 4

    /// - Parameter target: the language the result should be in, when it is translated (#65); `nil` or the
    ///   dictation's language for a rewrite, which is checked as it always was.
    /// - Parameter isKnownWord: the spell checker of your languages. A capitalized word inside a sentence that
    ///   it doesn't know counts as a name too, since the name tagger misses many (German above all).
    /// - Parameter style: the style of the rewrite; `nil` skips the checks that depend on it.
    /// - Parameter instruction: a spoken edit instruction (#101, D-45, model test only): its numbers may replace the
    ///   text's, and a misspelled name it fixes is still the name. `nil` checks as always.
    /// - Parameter spokenNumbers: for the developer style (#80, D-47): a number the dictation says in words may
    ///   come back as digits ("Swift sechs" as "Swift 6"), never after "halb" or "half" (a time).
    /// - Parameter context: a received message the dictation replies to (#119, D-65, model test only): the original
    ///   is the dictated instruction, a number of the reply may come from the message, the reply may be longer, and
    ///   a question in it is no added question. `nil` checks as always.
    public static func failure(original: String, rewritten: String, language: String, style: RewriteStyle? = nil,
                               target: String? = nil, instruction: String? = nil, spokenNumbers: Bool = false,
                               context: String? = nil, isKnownWord: ((String) -> Bool)? = nil) -> Failure? {
        let into = target ?? language
        let translating = into != language
        let result = rewritten.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isEmpty { return .empty }
        if isWrapped(result) { return .wrapped }
        if refuses(result, original: original, translating: translating) { return .refusal }
        if listLines(original) > 0, listLines(result) != listLines(original) { return .listLost }
        // A reply (#119, D-89): it must not speak as the message's sender, and must not follow the message's language.
        if let context {
            if ReplyChecks.takesSenderRole(reply: result, message: context, instruction: original, language: into) {
                return .senderRole
            }
            if ReplyChecks.followsMessageLanguage(reply: result, message: context, language: into) {
                return .languageChanged
            }
        }
        // An edit's times of day in digits are compared by the time check below, not as numbers (#78).
        let numbersOriginal = instruction == nil ? original : EditChecks.withoutDigitTimes(original)
        let numbersResult = instruction == nil ? result : EditChecks.withoutDigitTimes(result)
        if let context {
            let had = numbers(in: original), has = numbers(in: result), allowed = numbers(in: context)
            if has.keys.contains(where: { had[$0] == nil && allowed[$0] == nil }) || had.keys.contains(where: { has[$0] == nil }) {
                return .numberChanged
            }
        } else if let instruction, !numbers(in: instruction).isEmpty {
            if numbersChanged(original: numbersOriginal, result: numbersResult, instruction: instruction) { return .numberChanged }
        } else if numbers(in: numbersOriginal) != numbers(in: numbersResult) {
            let explained = (spokenNumbers || style == .developer) && SpokenNumbers.explain(
                original: numbers(in: original), result: numbers(in: result),
                spoken: SpokenNumbers.values(in: original, language: language),
                spokenInResult: SpokenNumbers.values(in: result, language: language))
            if !explained { return .numberChanged }
        }
        if let instruction, EditChecks.timeChanged(original: original, result: result, language: language, target: into,
                                                    instruction: instruction) {
            return .timeChanged
        }
        // An edit may word a condition in its own way ("pourvu que" for "à condition que", "provided"): the plain
        // words count on its side, as for a translation (#78).
        let loose = translating || instruction != nil
        // Translated, the dictation's phrases are counted in its language and the result's in the target's:
        // the lists mean the same in each. Plain words for "if" and "by" count on the result's side only then,
        // since "nur falls" mostly becomes plain "only if" or "if", and "bis Freitag" "by Friday".
        if let phrases = conditionPhrases[language], let resultPhrases = conditionPhrases[into],
           phraseCount(resultPhrases, in: result)
            + (loose ? phraseCount((plainConditionals[into] ?? []) + (translatedConditions[into] ?? []), in: result) : 0)
            < phraseCount(phrases, in: original) {
            return .conditionLost
        }
        if let phrases = warningPhrases[language], let resultPhrases = warningPhrases[into],
           phraseCount(resultPhrases + (translating ? translatedWarnings[into] ?? [] : []), in: result)
            < phraseCount(phrases, in: original) {
            return .warningLost
        }
        // An edit may ask for another meaning, and a reply is written from an instruction ("sag nicht zu").
        if instruction == nil, context == nil,
           losesNegation(original: original, language: language, result: result, resultLanguage: into) {
            return .negationLost
        }
        if deadlineCount(in: result, language: into)
            + (translating ? phraseCount(plainDeadlines[into] ?? [], in: result) : 0)
            < deadlineCount(in: original, language: language) {
            return .deadlineLost
        }
        if missesName(of: original, in: result, isKnownWord: isKnownWord, translating: translating,
                      nearMatch: instruction != nil, joinedWords: style == .developer) {
            return .nameMissing
        }
        if changesLanguage(result, from: into) { return .languageChanged }
        // A reply is written from a short instruction, so it may be several times as long; never without end (#119).
        if result.count > (context == nil ? Int(Double(original.count) * 1.5) + 20 : original.count * 4 + 300) {
            return .tooLong
        }
        if original.contains("?"), !result.contains("?") { return .questionLost }
        if context == nil, style == .informal || style == .short, !original.contains("?"), result.contains("?") {
            return .questionAdded
        }
        if let instruction, EditChecks.asksFormal(instruction), EditChecks.staysFamiliar(result, language: into) {
            return .informalAddress
        }
        return nil
    }

    /// With an instruction that names numbers (#101, "ändere die 14 auf 16"): every number of the result is the
    /// text's or the instruction's, and a number of the text may go only in place of a new one the instruction
    /// names ("shorten it to 2 sentences" needs no 2 in the result, and lets no number go).
    static func numbersChanged(original: String, result: String, instruction: String) -> Bool {
        let had = numbers(in: original), named = numbers(in: instruction), has = numbers(in: result)
        if has.keys.contains(where: { had[$0] == nil && named[$0] == nil }) { return true }
        let dropped = had.keys.filter { has[$0] == nil }.count
        let arrived = named.keys.filter { had[$0] == nil && has[$0] != nil }.count
        return dropped > arrived
    }

    /// Plain "if" per language, counted on a translation's side only (#65): see `conditionPhrases` for why
    /// a rewrite leaves them out.
    static let plainConditionals: [String: [String]] = [
        // "s'il" (and so "s'ils"): "si" before "il", as a translation writes "nur falls es" (#65, D-52).
        "de": ["wenn"], "en": ["if"], "fr": ["si", "s'il", "s’il"], "it": ["se"],
    ]

    /// More ways a translation says a condition or warning (#65): "provided you …", "außer es regnet", a
    /// German "Achtung" written "attention" in English. Counted on a translation's side only; the
    /// rewrite's lists stay as they are.
    static let translatedConditions: [String: [String]] = [
        "de": ["ausser"], "en": ["provided"], "fr": ["à condition de"], "it": ["a patto che"],
    ]
    static let translatedWarnings: [String: [String]] = ["en": ["attention"]]

    /// Plain words that set a deadline in a translation only (#65): "by Friday", "vor Freitag". Too common to
    /// count in a rewrite (see `deadlinePhrases`).
    static let plainDeadlines: [String: [String]] = [
        "de": ["vor"], "en": ["by"], "fr": [], "it": [],
    ]

    // MARK: - Rules

    /// Lines that start with a number and a period, as a dictated list writes them (#120).
    static func listLines(_ text: String) -> Int {
        text.split(separator: "\n").filter { line in
            let digits = line.prefix { $0.isNumber }
            return !digits.isEmpty && line.dropFirst(digits.count).hasPrefix(". ")
        }.count
    }

    static func isWrapped(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("<think") || lower.contains("</think") || lower.contains("dictation>") { return true }
        if text.contains("**") || text.hasPrefix("#") || text.hasPrefix("```") { return true }
        let quotes: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("„", "“"), ("«", "»"), ("'", "'")]
        if let first = text.first, let last = text.last, text.count > 1,
           quotes.contains(where: { $0.0 == first && $0.1 == last }) {
            return true
        }
        return false
    }

    /// Phrases of a refusal in the four languages; only counted when the dictation itself didn't say them.
    static let refusalPhrases = [
        "i can't", "i cannot", "i can not", "i'm sorry", "i am sorry", "i regret", "as an ai", "i'm unable",
        "i am unable", "ich kann nicht", "ich kann diese", "ich kann diesen", "ich kann den", "ich kann das nicht",
        "es tut mir leid", "leider kann ich", "je ne peux pas", "je suis désolé", "désolé, je", "non posso",
        "mi dispiace", "non è richiesto", "non sono in grado",
    ]

    /// "I can't" and the like, which a translation of "je ne pourrai pas" rightly writes (#65): in a
    /// translation only the apologies and "as an AI" count as a refusal.
    static let cannotPhrases: Set<String> = [
        "i can't", "i cannot", "i can not", "ich kann nicht", "ich kann diese", "ich kann diesen", "ich kann den",
        "ich kann das nicht", "je ne peux pas", "non posso",
    ]

    static func refuses(_ text: String, original: String, translating: Bool = false) -> Bool {
        let lower = normalizedApostrophes(text.lowercased())
        let originalLower = normalizedApostrophes(original.lowercased())
        return refusalPhrases.contains {
            !(translating && cannotPhrases.contains($0)) && lower.contains($0) && !originalLower.contains($0)
        }
    }

    /// Phrases that make a sentence hold only under a condition, per language, written as `phraseCount`
    /// compares them (lower case, "ss" for "ß", "que" for "qu'"). A result needs at least as many as the
    /// dictation, so another phrase of the list may take one's place but none may go. Plain "if", "wenn",
    /// "si" and "se" are left out: they also start indirect questions ("Do you know if …"), which a short
    /// rewrite may rightly turn into a direct one. A dropped one of those is not caught, a known gap.
    static let conditionPhrases: [String: [String]] = [
        // No phrase contains another ("nur falls" would count "falls" twice): "falls" covers "nur falls".
        "de": ["nur wenn", "falls", "sofern", "es sei denn", "ausser wenn", "vorausgesetzt", "unter der bedingung",
               "im fall, dass", "im falle, dass"],
        "en": ["only if", "unless", "provided that", "providing that", "as long as", "on condition that", "in case"],
        "fr": ["seulement si", "uniquement si", "sauf si", "à condition que", "à moins que", "pourvu que", "au cas où",
               "si jamais"],
        "it": ["solo se", "soltanto se", "solamente se", "a condizione che", "a meno che", "purché", "tranne se",
               "salvo che", "nel caso in cui", "qualora"],
    ]

    /// Words that warn, per language, compared as `conditionPhrases` are.
    static let warningPhrases: [String: [String]] = [
        "de": ["achtung", "vorsicht", "vorsichtig", "warnung", "gefahr", "gefährlich", "pass auf", "passt auf",
               "passen sie auf", "aufpassen"],
        "en": ["warning", "careful", "caution", "beware", "watch out", "danger", "dangerous"],
        "fr": ["attention", "prudence", "prudent", "prudente", "avertissement", "méfiez-vous", "méfie-toi", "danger",
               "dangereux", "dangereuse"],
        // Not "avviso": "a mio avviso" means "in my opinion".
        "it": ["attenzione", "prudenza", "prudente", "occhio", "pericolo", "pericoloso", "pericolosa",
               "attento", "attenta", "attenti"],
    ]

    /// Words that set a deadline, per language, compared as `conditionPhrases` are (#58). A result needs at
    /// least as many as the dictation. Plain English "by" is left out (too common), a known gap as plain "if"
    /// is. A word used otherwise ("von 8 bis 10", the verb "entro") and reworded away is a false alarm that
    /// only costs the rewrite.
    static let deadlinePhrases: [String: [String]] = [
        "de": ["bis", "spätestens"],
        "en": ["before", "until", "no later than", "at the latest"],
        "fr": ["avant", "d'ici", "au plus tard", "jusqu'à", "jusqu'au", "jusqu'aux"],
        // The articulated forms too: "fino al 15", "prima del lunedì" (the boundary keeps "fino a" from them).
        "it": ["entro", "prima di", "prima del", "prima della", "prima delle", "prima dei", "prima degli",
               "fino a", "fino al", "fino alla", "fino alle", "fino ai", "fino agli", "fino all", "al più tardi"],
    ]

    /// Uses of a deadline word that set no deadline, not counted: a farewell is a sentence of its own ("Bis
    /// morgen!", "Bis Montag um acht.", which the short style may drop; "Bis Freitag brauche ich …" is a
    /// deadline), "bis zu" is an amount, "prima di tutto" means "first of all".
    static let notDeadlines: [String: [String]] = [
        // A farewell starts the text or follows "!", "?" or the full stop of a word or number ("Kuchen.", "um 8."), not a colon or an
        // abbreviation ("Frist: bis Freitag.", "z.B. bis morgen." are deadlines).
        "de": ["(?:^|[!?]\\s*|(?<=\\p{L}{3}|\\p{N})\\.\\s+)[\"„“«(]?bis (?:bald|später|spaeter|dann|nachher|gleich|demnächst|morgen|übermorgen|"
               + "nächste woche|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag)(?: um [\\p{L}\\p{N}:.]+)?"
               + "\\s*(?:[!.]|$)",
               "(?<![\\p{L}\\p{N}-])bis zu(?![\\p{L}\\p{N}-])"],
        "it": ["(?<![\\p{L}\\p{N}-])prima di tutto(?![\\p{L}\\p{N}-])"],
    ]

    static func deadlineCount(in text: String, language: String) -> Int {
        guard let phrases = deadlinePhrases[language] else { return 0 }
        let normalized = normalizedForPhrases(text)
        let others = (notDeadlines[language] ?? []).reduce(0) { count, pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return count }
            return count + regex.numberOfMatches(in: normalized, range: NSRange(normalized.startIndex..., in: normalized))
        }
        return max(0, phraseCount(phrases, in: text) - others)
    }

    /// How often the phrases occur as whole words: not inside a longer word ("ausserdem", "attentionné") or a
    /// word joined by a hyphen ("avant-hier").
    static func phraseCount(_ phrases: [String], in text: String) -> Int {
        let normalized = normalizedForPhrases(text)
        return phrases.reduce(0) { count, phrase in
            // A comma between the words counts as written either way: "nur, wenn" is "nur wenn" (#70).
            let words = phrase.split(whereSeparator: { $0 == " " || $0 == "," }).map { NSRegularExpression.escapedPattern(for: String($0)) }
            let pattern = "(?<![\\p{L}\\p{N}-])" + words.joined(separator: ",?\\s+") + "(?![\\p{L}\\p{N}-])"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return count }
            return count + regex.numberOfMatches(in: normalized, range: NSRange(normalized.startIndex..., in: normalized))
        }
    }

    /// Lower case, straight apostrophes, "ss" for "ß", and "que" for French "qu'": "à condition qu'il" is
    /// "à condition que il".
    private static func normalizedForPhrases(_ text: String) -> String {
        normalizedApostrophes(text.lowercased()).replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "(?<![\\p{L}])qu'", with: "que ", options: .regularExpression)
    }

    /// The numbers of a text, thousands separators taken out and the decimal mark written as a point, so "30'000", "30 000"
    /// and "30.000" are the same number, and "2,5" is "2.5" but never "25" (#279, D-141). Counted, so a dropped repeat
    /// counts too.
    static func numbers(in text: String) -> [String: Int] {
        var counts: [String: Int] = [:]
        var current = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            if character.isASCII, character.isNumber {
                current.append(character)
                continue
            }
            let joins = "'’., \u{00A0}\u{202F}".contains(character)
            if joins, !current.isEmpty, index + 1 < characters.count, characters[index + 1].isASCII,
               characters[index + 1].isNumber {
                if ".,".contains(character) {
                    let digits = characters[(index + 1)...].prefix { $0.isASCII && $0.isNumber }.count
                    // "30.000" is thirty thousand; "0.125", "2.5" and "5.10" are not.
                    let thousands = digits == 3 && current != "0" && !current.contains(".")
                    if !thousands { current.append(".") }
                }
                continue
            }
            if !current.isEmpty { counts[current, default: 0] += 1 }
            current = ""
        }
        if !current.isEmpty { counts[current, default: 0] += 1 }
        return counts
    }

    /// Words that negate, per language, as patterns of whole words (#279, D-141). "No" and "Nein" at the start of an answer
    /// ("No, that works") are left out: a rewrite may drop them.
    static let negationPatterns: [String: String] = [
        "de": "nicht|nichts|nie|niemals|niemand(?:en|em)?|kein(?:e|en|em|er|es)?|weder",
        "en": "not|cannot|never|nothing|nobody|none|neither|no(?![,.!?]| later than)|\\p{L}+n't",
        "fr": "pas|jamais|rien|aucune?",
        // "a meno che non" is "unless", a condition (#57).
        "it": "(?<!a meno che )non|mai|né|niente|nulla|nessun[oa]?",
        "es": "no(?![,.!?])|nunca|jamás|nada|nadie|ning(?:ún|uno|una)|tampoco",
    ]

    static func negationCount(in text: String, language: String) -> Int {
        guard let words = negationPatterns[language],
              let regex = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}'-])(?:" + words + ")(?![\\p{L}\\p{N}-])")
        else { return 0 }
        let normalized = normalizedApostrophes(text.lowercased())
        return regex.numberOfMatches(in: normalized, range: NSRange(normalized.startIndex..., in: normalized))
    }

    /// Whether the result says fewer negations than the dictation. Languages negate differently ("non ho visto niente",
    /// "I saw nothing"), so a translation only fails when none is left.
    static func losesNegation(original: String, language: String, result: String, resultLanguage: String) -> Bool {
        let had = negationCount(in: original, language: language)
        guard had > 0, negationPatterns[resultLanguage] != nil else { return false }
        let has = negationCount(in: result, language: resultLanguage)
        return language == resultLanguage ? has < had : has == 0
    }

    /// Names of people, places and organizations in the dictation that the result no longer has.
    /// - Parameter translating: for a translation (#65), which may write "Zurich" for "Zürich" and "Madame
    ///   Brunner" for "Frau Brunner": accents are ignored, each word of a name is looked for on its own
    ///   without titles, and a word that starts a sentence and that the spell checker knows ("Porto io il
    ///   vino") is no name.
    /// - Parameter nearMatch: for an edit (#101), a misspelled name the edit fixed counts as kept: a "name" the
    ///   spell checker doesn't know (the misspelling made it look like one) whose result has a new word, not in
    ///   the text, one letter away (two from eight letters on) that the spell checker knows. "Huber" never
    ///   becomes the "über" already in the text.
    static func missesName(of original: String, in result: String, isKnownWord: ((String) -> Bool)?,
                           translating: Bool = false, nearMatch: Bool = false, joinedWords: Bool = false) -> Bool {
        let wordsOf = { (text: String) in text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) }
        let originalWords = Set(wordsOf(original))
        let resultWords = nearMatch ? Set(wordsOf(result)) : []
        let newWords = resultWords.subtracting(originalWords)
        func nearlyIn(_ name: String) -> Bool {
            guard let isKnownWord else { return false }
            return name.split(whereSeparator: { !$0.isLetter }).allSatisfy { part in
                let word = part.lowercased()
                if resultWords.contains(word) { return true }
                let limit = word.count >= 8 ? 2 : 1
                return word.count >= 5 && !isKnownWord(word) && newWords.contains {
                    abs($0.count - word.count) <= limit && isKnownWord($0) && distance($0, word) <= limit
                }
            }
        }
        guard translating else {
            // In the developer style a file name said without dot ("utils py") is written utils.py, and the tagger
            // may take it with its neighbours for one name ("Apri utils py"): every word of it is there (#122, D-59).
            let writtenWords = Set(wordsOf(result))
            return names(in: original, isKnownWord: isKnownWord).contains {
                result.range(of: $0, options: [.caseInsensitive]) == nil && !(nearMatch && nearlyIn($0))
                    && !(joinedWords && wordsOf($0).allSatisfy(writtenWords.contains))
            }
        }
        let words = names(in: original, isKnownWord: isKnownWord).flatMap { name in
            name.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                .filter { !titles.contains($0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
                // "stazione di Bellinzona" is translated "Bellinzona station": its lowercase words are translated
                // too; a word with a capital anywhere ("Bellinzona", "iPhone") is the name (#65, D-52).
                .filter { $0.contains(where: \.isUppercase) }
        }
        return words.contains { word in
            if result.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil { return false }
            // "Zürichsee" written "Lake Zurich", "Winterthur" "Winterthour" (#78).
            if EditChecks.hasPlace(word, in: result) { return false }
            if let isKnownWord, isKnownWord(word.lowercased()),
               let range = original.range(of: word), startsSentence(original, at: range.lowerBound) {
                return false
            }
            return true
        }
    }

    /// Edit distance (insertions, deletions, substitutions) between two words.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let saved = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = saved
            }
        }
        return row[b.count]
    }

    /// Titles and greetings a translation changes ("Liebe Frau" becomes "Chère Madame"), and polite
    /// pronouns the name tagger takes for a name ("Ihre").
    static let titles: Set<String> = [
        "frau", "herr", "herrn", "fräulein", "dr", "monsieur", "madame", "mademoiselle", "signora", "signor",
        "signore", "signorina", "mr", "mrs", "ms", "miss", "sir", "liebe", "lieber", "liebes", "sehr", "geehrte",
        "geehrter", "cher", "chère", "caro", "cara", "gentile", "egregio", "dear", "ihre", "ihr", "ihnen", "sie",
    ]

    static func names(in text: String, isKnownWord: ((String) -> Bool)?) -> Set<String> {
        var names = Set<String>()
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        let kinds: Set<NLTag> = [.personalName, .placeName, .organizationName]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if let tag, kinds.contains(tag) { names.insert(String(text[range])) }
            return true
        }
        guard let isKnownWord else { return names }
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { word, range, _, _ in
            guard let word, word.count > 1, let first = word.first, first.isUppercase,
                  word.allSatisfy(\.isLetter), !startsSentence(text, at: range.lowerBound),
                  !isKnownWord(word), !isKnownWord(word.lowercased())
            else { return }
            names.insert(word)
        }
        return names
    }

    /// Whether a word is the first of its sentence: nothing but spaces and quotes since the last ".", "!",
    /// "?" or ":" (or the start).
    static func startsSentence(_ text: String, at index: String.Index) -> Bool {
        var position = index
        while position > text.startIndex {
            position = text.index(before: position)
            let character = text[position]
            if character.isWhitespace || "\"'“”„«»(".contains(character) { continue }
            return ".!?:¿¡".contains(character)
        }
        return true
    }

    static func changesLanguage(_ text: String, from language: String) -> Bool {
        guard DictationStats.wordCount(of: text) >= minimumWordsForLanguage else { return false }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = ["de", "fr", "it", "en", "es"].map { NLLanguage(rawValue: $0) }
        recognizer.processString(text)
        guard let found = recognizer.dominantLanguage?.rawValue else { return false }
        return found != language
    }

    private static func normalizedApostrophes(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'")
    }
}
