import Foundation
import NaturalLanguage

/// Removes what people say but do not mean to write: filler sounds ("ähm", "uh", "euh", a hummed "M")
/// and self-corrections ("um 3, nein, um 4 Uhr" becomes "um 4 Uhr").
///
/// The rules are deliberately conservative: when a sentence could be read either way it is left alone,
/// because deleting words the speaker meant is worse than leaving a correction in.
public enum Disfluencies {

    public static func clean(_ text: String) -> String {
        // Transcripts have no line breaks, but keep any that are there by cleaning line by line.
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { cleanLine(String($0)) }
            .joined(separator: "\n")
    }

    static func cleanLine(_ line: String) -> String {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(Token.init)
        guard !tokens.isEmpty else { return line }
        let english = isEnglish(line)
        let withoutFillers = removeFillers(tokens, english: english)
        let withoutRepeats = removeRepeats(withoutFillers)
        let withoutCorrections = removeCorrections(withoutRepeats)
        return withoutCorrections.map(\.text).joined(separator: " ")
    }

    // MARK: - Tokens

    /// A word with the punctuation attached to it: `«Hallo,` is leading `«`, word `Hallo`, trailing `,`.
    struct Token: Equatable {
        var leading: String
        var word: String
        var trailing: String
        /// A filler was removed right after this word: the speaker paused there, like a comma.
        var pauseAfter = false

        init(_ chunk: Substring) {
            let characters = Array(chunk)
            var start = 0
            var end = characters.count
            while start < end, !Token.isWordCharacter(characters[start]) { start += 1 }
            while end > start, !Token.isWordCharacter(characters[end - 1]) { end -= 1 }
            leading = String(characters[0..<start])
            word = String(characters[start..<end])
            trailing = String(characters[end...])
        }

        static func isWordCharacter(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
        }

        var text: String { leading + word + trailing }
        var lower: String { word.precomposedStringWithCanonicalMapping.lowercased() }
        var endsSentence: Bool { trailing.contains { ".!?…".contains($0) } }
        var endsQuestionOrExclamation: Bool { trailing.contains { "?!".contains($0) } }
        var hasComma: Bool { trailing.contains { ",;".contains($0) } }
        var isNumeric: Bool { !word.isEmpty && word.allSatisfy { $0.isNumber || ":.,".contains($0) } }
        var isCapitalized: Bool { word.first?.isUppercase ?? false }
    }

    private static func isSentenceStart(_ index: Int, in tokens: [Token]) -> Bool {
        index == 0 || tokens[index - 1].endsSentence
    }

    // MARK: - Fillers

    /// Filler sounds in all supported languages, matched against the whole word. Stretched forms
    /// ("ähhm", "hmmm") count too. Words that are also real words somewhere ("eh" is German for
    /// "anyway", "er" is German for "he") are not in this list.
    private static let universalFiller = try! NSRegularExpression(
        pattern: "^(ä+h+m*|ä+m+|ö+h+m*|e+h+m+|e+h{2,}|u+h+m*|u+m{2,}|e+r+m+|e+u+h+|h+e+u{2,}|h+m{2,}|m{3,})$",
        options: [.caseInsensitive])

    /// Short hums that are only fillers at the start of a sentence ("M, ich glaube"), never in
    /// the middle ("Grösse M").
    private static let sentenceStartFillers: Set<String> = ["mh", "mmh"]

    /// Hums that are also a unit or a word ("18 mm", "800 hm", "Heu"): fillers only between pauses, never after a number
    /// and, inside a sentence, never with a capital (#278, D-141).
    private static let humsOrWords: Set<String> = ["mm", "hm", "heu"]

    /// Words after which a comma is required, so the comma before a removed filler stays
    /// ("fragen, äh, ob du" becomes "fragen, ob du").
    private static let clauseStarters: Set<String> = [
        "dass", "ob", "weil", "wenn", "obwohl", "damit", "sodass", "bevor", "nachdem", "falls",
        "sondern", "aber", "denn", "wobei", "sobald", "solange", "but", "mais", "ma", "pero",
    ]

    /// - Parameter previous: the word before, as said; `nil` at the start of the text.
    static func isFiller(_ token: Token, previous: Token?, atSentenceStart: Bool, isOnlyToken: Bool, english: Bool) -> Bool {
        let word = token.lower
        guard !word.isEmpty, token.leading.isEmpty else { return false }
        if universalFiller.firstMatch(in: word, range: NSRange(word.startIndex..., in: word)) != nil {
            return true
        }
        switch word {
        case "um":
            // German "um" is a preposition ("um 3 Uhr") and the end of a separable verb ("Wir ziehen im März um, weil …",
            // #278), so outside English it is a filler only at a sentence start, before a pause.
            return english || isOnlyToken || (atSentenceStart && (token.hasComma || token.endsSentence))
        case "er":
            // Not "the ER" (#278).
            return english && token.word != "ER"
        case "so", "also":
            // "So, can you send it?" and, not in English, "Also, kannst du …" (#123, D-66); "Also gut" and a lone
            // "So." stay.
            return atSentenceStart && token.trailing == "," && !isOnlyToken && (word == "so" || !english)
        case "m":
            // Not "M. Dupont" and not the answer "M." to a question about a size (#278).
            return isOnlyToken || (atSentenceStart && token.hasComma)
        default:
            if humsOrWords.contains(word) {
                if isOnlyToken { return true }
                if atSentenceStart { return !token.trailing.isEmpty }
                guard let previous, !previous.isNumeric, !token.isCapitalized else { return false }
                return previous.hasComma && !token.trailing.isEmpty
            }
            if sentenceStartFillers.contains(word) {
                return isOnlyToken || (atSentenceStart && !token.trailing.isEmpty)
            }
            return false
        }
    }

    /// English "like" and "you know" said as fillers, which the model writes between commas ("It was, like, really
    /// slow, you know, so I restarted it."), #123. Without a comma on both sides they are words ("I like it", "Do you
    /// know the way?", "fruits like apples"); other languages keep them.
    static func discourseFillers(_ tokens: [Token], english: Bool) -> Set<Int> {
        guard english else { return [] }
        var found: Set<Int> = []
        for index in tokens.indices where index > 0 && tokens[index - 1].hasComma && !tokens[index - 1].endsSentence {
            let token = tokens[index]
            guard token.leading.isEmpty else { continue }
            if token.lower == "like", token.trailing == "," {
                found.insert(index)
            } else if token.lower == "you", token.trailing.isEmpty, index + 1 < tokens.count,
                      tokens[index + 1].lower == "know", tokens[index + 1].trailing == "," {
                found.formUnion([index, index + 1])
            }
        }
        return found
    }

    /// English words that start a clause, so the comma before a removed "like" or "you know" stays ("slow, you
    /// know, so I restarted it").
    private static let englishClauseStarters: Set<String> = [
        "so", "and", "because", "which", "that", "if", "when", "while", "although", "then",
    ]

    static func removeFillers(_ tokens: [Token], english: Bool) -> [Token] {
        var output: [Token] = []
        var capitalizeNext = false
        let discourse = discourseFillers(tokens, english: english)

        for index in tokens.indices {
            var token = tokens[index]
            let atSentenceStart = output.isEmpty || output[output.count - 1].endsSentence
            let filler = discourse.contains(index) || isFiller(token, previous: index > 0 ? tokens[index - 1] : nil,
                                                               atSentenceStart: atSentenceStart, isOnlyToken: tokens.count == 1, english: english)
            guard filler else {
                if capitalizeNext {
                    token.word = token.word.prefix(1).uppercased() + token.word.dropFirst()
                    capitalizeNext = false
                }
                output.append(token)
                continue
            }

            if atSentenceStart {
                // "Ähm, ich wollte" → "Ich wollte"; a filler that is a whole sentence ("Äh.") just goes.
                capitalizeNext = !token.endsSentence || capitalizeNext
                continue
            }

            let previousIndex = output.count - 1
            output[previousIndex].pauseAfter = true
            if token.endsSentence {
                // "Das war's, äh." → "Das war's."
                let terminator = String(token.trailing.filter { ".!?…".contains($0) })
                output[previousIndex].trailing = output[previousIndex].trailing
                    .filter { !",;:".contains($0) } + terminator
                continue
            }

            // In the middle of a sentence the model puts commas around the filler. Keep the comma
            // before it only where one belongs: after an opening word ("Ja, äh, das") or before a
            // subordinate clause ("fragen, äh, ob du").
            let previousIsSentenceStart = previousIndex == 0 || output[previousIndex - 1].endsSentence
            let nextWord = tokens.indices.dropFirst(index + 1).first { !discourse.contains($0) }.map { tokens[$0].lower } ?? ""
            let keepComma = previousIsSentenceStart || clauseStarters.contains(nextWord)
                || (english && englishClauseStarters.contains(nextWord))
            if !keepComma, output[previousIndex].hasComma {
                output[previousIndex].trailing = output[previousIndex].trailing.filter { !",;".contains($0) }
            }
        }
        return output
    }

    // MARK: - Repeated words

    /// Short function words a speaker repeats by accident ("on the the new page", "Das ist ist"), #123, D-66. Left
    /// out because the double is real: German articles and relative pronouns ("die die Rechnung", "dass das das"),
    /// "that that", "had had", "is is", "nous nous", "vous vous", "che che", "que que", and words that are doubled in
    /// real sentences ("I told you you were right", "what it was was odd", "log in in the app", "turn it on on Monday",
    /// "ob es es schafft", "wer das sagt, hat hat", "ce qui est est", "Will will", "no no", and since #278 "Könnt ihr ihr
    /// helfen", "ab und zu zu spät", "ton ton", "son son", "if you need it it is there"); content words are never
    /// here ("very very", "sehr sehr").
    static let repeatable: Set<String> = [
        "the", "a", "an", "to", "of", "at", "for", "with", "and", "or", "but", "we", "he", "she",
        "they", "my", "our", "your", "be", "would", "this",
        "ist", "ich", "du", "er", "wir", "und", "oder", "aber", "ein", "eine", "einen", "einem", "einer",
        "im", "an", "am", "auf", "von", "vom", "für", "bei", "nicht", "wird", "habe", "bin", "sind",
        "war", "auch",
        "le", "la", "les", "un", "une", "de", "du", "des", "et", "je", "il", "elle", "à", "en", "au", "pour",
        "pas", "ce", "ça", "c'est", "j'ai", "mon", "ma", "mes", "ta", "tes", "sa", "ses", "notre", "votre",
        "lo", "i", "gli", "uno", "di", "da", "e", "è", "per", "con", "mi", "ho",
        "el", "los", "las", "del", "y", "por", "para", "me",
    ]

    /// Function words that are doubled in real sentences, so two stay ("I told you you were right", "turn it on on
    /// Monday", "ob es es schafft"); said three times or more ("mit mit mit") they are a stutter and are written once,
    /// as the most used open-source dictation app does for every word (#123, D-66). Content words, numbers and names are never collapsed ("sehr sehr
    /// sehr", "nein nein nein", "4 4 4").
    static let doubledInRealSentences: Set<String> = [
        "you", "was", "in", "on", "mit", "hat", "es", "est", "will", "can", "no", "non", "are", "is", "that", "had",
        "der", "die", "das", "den", "dem", "des", "ihr", "zu", "it", "ton", "son", "nous", "vous", "che", "que", "se",
    ]

    /// Writes a repeated function word once: the same word with nothing between (no comma), the repeats in small
    /// letters (a name such as "Bora Bora" stays). Twice is enough for `repeatable`, three times for
    /// `doubledInRealSentences`.
    static func removeRepeats(_ tokens: [Token]) -> [Token] {
        var output: [Token] = []
        var index = 0
        while index < tokens.count {
            let first = tokens[index]
            var end = index + 1
            while end < tokens.count, tokens[end - 1].trailing.isEmpty, tokens[end].leading.isEmpty,
                  tokens[end].lower == first.lower, !tokens[end].isCapitalized, !tokens[end].isNumeric {
                end += 1
            }
            let count = end - index
            let startsSentence = output.isEmpty || output[output.count - 1].endsSentence
            let collapse = !first.isNumeric && (!first.isCapitalized || startsSentence)
                && ((count >= 2 && repeatable.contains(first.lower))
                    || (count >= 3 && doubledInRealSentences.contains(first.lower)))
            if collapse {
                var kept = first
                kept.trailing = tokens[end - 1].trailing
                output.append(kept)
            } else {
                output.append(contentsOf: tokens[index..<end])
            }
            index = end
        }
        return output
    }

    private static func isEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .german, .french, .italian, .spanish]
        recognizer.processString(text)
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first else {
            return false
        }
        return language == .english && probability > 0.6
    }

    // MARK: - Self-corrections

    /// Phrases that announce a correction, lowercased. They only count with punctuation on both
    /// sides (", nein," or ". No wait,"), which is how the model writes the pause around them.
    private static let markers: [[String]] = [
        // German
        ["nein"], ["nee"], ["nein", "warte"], ["warte"], ["ich", "meine"], ["ich", "mein"], ["ich", "meinte"],
        ["sorry"], ["entschuldigung"], ["pardon"], ["besser", "gesagt"], ["oder", "besser", "gesagt"],
        // English
        ["no"], ["no", "wait"], ["wait"], ["i", "mean"], ["i", "meant"], ["or", "rather"], ["actually"],
        // French
        ["non"], ["non", "attends"], ["attends"], ["je", "veux", "dire"], ["ou", "plutôt"],
        // Italian
        ["cioè"], ["anzi"], ["volevo", "dire"], ["scusa"], ["scusate"], ["aspetta"], ["no", "aspetta"],
        // Spanish
        ["digo"], ["quiero", "decir"], ["perdón"], ["mejor", "dicho"], ["espera"], ["no", "espera"],
    ]

    /// A correction that starts with a negation repeats a point instead of fixing it
    /// ("Non lo so, no, non credo"), so it is left alone.
    private static let negations: Set<String> = [
        "nicht", "kein", "keine", "not", "no", "never", "non", "ne", "pas", "jamais", "nessun", "nunca", "nada",
    ]

    /// More words that negate. A stretch that holds one is never deleted as a mistake: "Leider kann ich nicht kommen,
    /// sorry, ich bin krank" lost its "nicht" (#278, D-141).
    private static let moreNegations: Set<String> = [
        "keinen", "keinem", "keiner", "keines", "nichts", "nie", "niemals", "niemand", "niemanden", "niemandem",
        "cannot", "nothing", "nobody", "none", "rien", "aucun", "aucune",
        "niente", "nulla", "mai", "nessuno", "nessuna", "nadie", "ningún", "ninguno", "ninguna", "tampoco",
    ]

    private static func negates(_ token: Token) -> Bool {
        let word = token.lower.replacingOccurrences(of: "’", with: "'")
        return negations.contains(word) || moreNegations.contains(word) || word.hasSuffix("n't") || word.hasPrefix("n'")
    }

    /// Markers that are as often an apology or a request to wait as a correction ("…, sorry, ich bin krank"): what follows
    /// must be short, or put one number in the place of another (#278, D-141).
    private static let softMarkers: Set<String> = [
        "sorry", "entschuldigung", "pardon", "warte", "wait", "attends", "scusa", "scusate", "aspetta", "perdón", "espera",
    ]

    /// Verbs that show a new clause instead of a corrected phrase ("den Schlüssel, nein, den habe ich").
    private static let clauseVerbs: Set<String> = [
        "ist", "sind", "war", "waren", "bin", "bist", "habe", "hast", "hat", "haben", "hatte", "kann", "muss", "wird",
        "is", "are", "was", "were", "am", "have", "has", "had", "can", "will", "must",
        "est", "suis", "sont", "était", "ai", "a", "ont", "è", "sono", "era", "ho", "ha", "es", "está", "estoy", "son", "he",
    ]

    private static let pronouns: Set<String> = [
        "ich", "du", "er", "sie", "es", "wir", "ihr", "man", "i", "you", "he", "she", "it", "we", "they",
        "je", "j'ai", "tu", "il", "elle", "on", "nous", "vous", "io", "lui", "lei", "noi", "yo", "tú", "él", "ella",
    ]

    /// Whether what follows a marker takes the place of `mistake` rather than starting a clause of its own.
    private static func replaces(_ mistake: ArraySlice<Token>, with repair: ArraySlice<Token>, softly: Bool) -> Bool {
        // "keinen Kaffee, nein, keinen Tee" corrects a negation with one.
        if mistake.contains(where: negates), !repair.prefix(mistake.count).contains(where: negates) { return false }
        // "Morgen fahre ich nach Bern, nein, ich bleibe": a repeated pronoun starts a new clause unless the next word is
        // repeated too ("I go to Bern, no, I go to Basel").
        if mistake.count > 1, let first = repair.first, pronouns.contains(first.lower),
           mistake.dropFirst().first?.lower != repair.dropFirst().first?.lower { return false }
        let said = Set(mistake.map(\.lower))
        let isNewClause = { (words: ArraySlice<Token>) in
            words.contains { clauseVerbs.contains($0.lower) && !said.contains($0.lower) }
        }
        // "am Montag, nein, am Dienstag ist es besser" may go on; a verb in the place of a corrected word may not.
        if isNewClause(repair.prefix(mistake.count)) { return false }
        guard softly else { return true }
        if let last = mistake.last, last.isNumeric, let swapped = repair.dropFirst(mistake.count - 1).first, swapped.isNumeric {
            return true
        }
        let end = repair.firstIndex { $0.hasComma || $0.endsSentence } ?? repair.endIndex - 1
        let phrase = repair[repair.startIndex...end]
        return phrase.count <= maximumFragment && !isNewClause(phrase)
    }

    /// How far back the corrected words may start, in words before the marker.
    private static let maximumReparandum = 4
    /// When the correction starts a new sentence ("at three. No wait, at four."), both parts must be short.
    private static let maximumFragment = 3

    static func removeCorrections(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        // Several corrections in one dictation are handled one after another.
        for _ in 0..<8 {
            guard let range = nextCorrection(in: tokens) else { break }
            tokens.removeSubrange(range)
        }
        return tokens
    }

    /// The words to delete for the first correction found: from the start of the corrected words
    /// up to and including the marker.
    static func nextCorrection(in tokens: [Token]) -> Range<Int>? {
        for markerStart in tokens.indices where markerStart > 0 {
            guard let markerLength = markerLength(in: tokens, at: markerStart) else { continue }
            let repairStart = markerStart + markerLength
            guard repairStart < tokens.count else { continue }

            let before = tokens[markerStart - 1]
            let repair = tokens[repairStart]
            guard !repair.word.isEmpty,
                  before.hasComma || before.pauseAfter || before.endsSentence,
                  !before.endsQuestionOrExclamation,
                  !negations.contains(repair.lower)
            else { continue }

            let crossesSentence = before.endsSentence
            if crossesSentence {
                // Only a short fragment may correct the end of the previous sentence.
                let repairLength = (tokens[repairStart...].firstIndex(where: \.endsSentence) ?? tokens.count - 1)
                    - repairStart + 1
                guard repairLength <= maximumFragment else { continue }
            }
            let window = crossesSentence ? maximumFragment : maximumReparandum

            // 1. The correction repeats the word the mistake started with: "um 3, nein, um 4".
            var start: Int?
            var index = markerStart - 1
            while index >= 0, markerStart - index <= window {
                if index < markerStart - 1, tokens[index].endsSentence { break }
                if tokens[index].lower == repair.lower {
                    start = index
                    break
                }
                index -= 1
            }

            // 2. One number replaces another ("um 3, nein, 4 Uhr"), or one name or noun replaces
            //    another and nothing follows it ("am Montag, nein, Dienstag."). A capitalised word with
            //    more after it may start a new thought ("kein Problem, nein, Sie können gerne kommen").
            if start == nil {
                let replaced = tokens[markerStart - 1]
                let repairStandsAlone = repair.hasComma || repair.endsSentence || repairStart == tokens.count - 1
                let sameKind = (replaced.isNumeric && repair.isNumeric)
                    || (replaced.isCapitalized && repair.isCapitalized && repairStandsAlone
                        && !replaced.isNumeric && !repair.isNumeric)
                if sameKind, replaced.lower != repair.lower { start = markerStart - 1 }
            }

            // The first word of a sentence is never part of the mistake: "The plan is fine, I mean,
            // the budget is tight" is an explanation, not a correction.
            guard let start, !isSentenceStart(start, in: tokens) else { continue }
            let softly = markerLength == 1 && softMarkers.contains(tokens[markerStart].lower)
            guard replaces(tokens[start..<markerStart], with: tokens[repairStart...], softly: softly) else { continue }
            return start..<repairStart
        }
        return nil
    }

    /// Length of the marker phrase starting at `index`, if there is one that ends with a comma
    /// ("No, wait," and "No wait," both count).
    private static func markerLength(in tokens: [Token], at index: Int) -> Int? {
        var best: Int?
        for marker in markers where index + marker.count <= tokens.count {
            let candidate = tokens[index..<(index + marker.count)]
            guard zip(candidate, marker).allSatisfy({ $0.lower == $1 }),
                  candidate.first?.leading.isEmpty == true,
                  candidate.dropLast().allSatisfy({ $0.trailing.isEmpty || $0.trailing == "," }),
                  let last = candidate.last, last.hasComma || last.pauseAfter
            else { continue }
            best = max(best ?? 0, marker.count)
        }
        return best
    }
}
