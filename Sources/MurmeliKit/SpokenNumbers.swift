import Foundation

/// Numbers a dictation says in words, for the developer style (#80, D-47): "Swift sechs" may come back as
/// "Swift 6", "Python drei Punkt neun" as "Python 3.9". Values are written the way `RewriteCheck.numbers(in:)`
/// counts digits, decimal marks taken out ("3.9" counts as "39").
enum SpokenNumbers {

    /// Words before a number that make it a time ("halb zehn" is 9:30), never a plain number.
    static let timeWords: Set<String> = ["halb", "halbe", "half", "demi", "demie", "mezzo", "mezza"]

    /// Words between two numbers that make them one version or decimal: "fünf Punkt zehn" is "5.10".
    static let decimalWords: Set<String> = ["punkt", "komma", "point", "virgule", "punto", "virgola", "dot"]

    /// Words that are an article as often as a number; they count only after a decimal word ("drei Punkt eins").
    static let articles: Set<String> = ["ein", "eine", "un", "une", "uno", "una", "one"]

    static let simple: [String: [String: Int]] = [
        "de": ["null": 0, "ein": 1, "eins": 1, "eine": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6,
               "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12, "dreizehn": 13,
               "vierzehn": 14, "fünfzehn": 15, "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19,
               "zwanzig": 20, "dreissig": 30, "vierzig": 40, "fünfzig": 50, "sechzig": 60, "siebzig": 70,
               "achtzig": 80, "neunzig": 90],
        "en": ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
               "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
               "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
               "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90],
        "fr": ["zéro": 0, "un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7,
               "huit": 8, "neuf": 9, "dix": 10, "onze": 11, "douze": 12, "treize": 13, "quatorze": 14,
               "quinze": 15, "seize": 16, "vingt": 20, "trente": 30, "quarante": 40, "cinquante": 50,
               "soixante": 60, "septante": 70, "huitante": 80, "nonante": 90],
        "it": ["zero": 0, "uno": 1, "una": 1, "due": 2, "tre": 3, "tré": 3, "quattro": 4, "cinque": 5, "sei": 6,
               "sette": 7, "otto": 8, "nove": 9, "dieci": 10, "undici": 11, "dodici": 12, "tredici": 13,
               "quattordici": 14, "quindici": 15, "sedici": 16, "diciassette": 17, "diciotto": 18,
               "diciannove": 19, "venti": 20, "trenta": 30, "quaranta": 40, "cinquanta": 50, "sessanta": 60,
               "settanta": 70, "ottanta": 80, "novanta": 90],
    ]

    /// The numbers said in words, counted.
    static func values(in text: String, language: String) -> [String: Int] {
        guard let words = simple[language] else { return [:] }
        let tokens = Self.tokens(text)
        var counts: [String: Int] = [:]
        var index = 0
        while index < tokens.count {
            let afterTime = index > 0 && timeWords.contains(tokens[index - 1])
            guard !afterTime, !articles.contains(tokens[index]),
                  var (value, next) = cardinal(tokens, at: index, words: words, language: language) else {
                index += 1
                continue
            }
            var digits = String(value)
            // "fünf Punkt zehn": one number, as "5.10" counts.
            while next + 1 < tokens.count, decimalWords.contains(tokens[next]),
                  let (part, after) = cardinal(tokens, at: next + 1, words: words, language: language) {
                digits += String(part)
                next = after
                value = part
            }
            counts[digits, default: 0] += 1
            index = next
        }
        return counts
    }

    /// The words of a text in lower case, with "," where punctuation stands, so "Node twenty, one more" is 20 and
    /// not 21. A hyphen joins ("dix-sept").
    static func tokens(_ text: String) -> [String] {
        var tokens: [String] = []
        for chunk in text.lowercased().replacingOccurrences(of: "ß", with: "ss").split(whereSeparator: \.isWhitespace) {
            tokens += chunk.split(whereSeparator: { !$0.isLetter }).map(String.init)
            if let last = chunk.last, ",;:.!?".contains(last) { tokens.append(",") }
        }
        return tokens
    }

    /// The number starting at `index` and the index after it: "einundzwanzig", "twenty one", "vingt et un",
    /// "dix-sept", "ventuno".
    static func cardinal(_ tokens: [String], at index: Int, words: [String: Int], language: String) -> (Int, Int)? {
        let token = tokens[index]
        if let value = words[token] {
            let next = index + 1
            // Tens followed by a unit: "twenty one", "vingt et un", and in French "dix sept", "soixante dix".
            if value >= 20 || (language == "fr" && value == 10), value % 10 == 0, next < tokens.count {
                var unitIndex = next
                if language == "fr", tokens[next] == "et", next + 1 < tokens.count { unitIndex = next + 1 }
                let below = language == "fr" && (value == 10 || value == 60) ? 20 : 10
                if let unit = words[tokens[unitIndex]], unit > 0, unit < below {
                    return (value + unit, unitIndex + 1)
                }
            }
            return (value, next)
        }
        switch language {
        case "de":
            // "einundzwanzig", "fünfundvierzig".
            if let range = token.range(of: "und"), range.lowerBound != token.startIndex {
                let unit = words[String(token[..<range.lowerBound])] ?? (token.hasPrefix("ein") ? 1 : nil)
                if let unit, unit < 10, let tens = words[String(token[range.upperBound...])], tens >= 20,
                   tens % 10 == 0 {
                    return (tens + unit, index + 1)
                }
            }
        case "it":
            // "ventuno", "trentadue", "ventotto": tens without their last vowel before uno and otto.
            for (tensWord, tens) in words where tens >= 20 && tens % 10 == 0 {
                for stem in [tensWord, String(tensWord.dropLast())] where token.hasPrefix(stem) && token != stem {
                    if let unit = words[String(token.dropFirst(stem.count))], unit > 0, unit < 10 {
                        return (tens + unit, index + 1)
                    }
                }
            }
        default:
            break
        }
        return nil
    }

    /// True when every number the result has and the dictation hasn't is one the dictation says in words that
    /// the result no longer says ("Swift sechs" became "Swift 6"), and no number of the dictation is gone.
    static func explain(original: [String: Int], result: [String: Int], spoken: [String: Int],
                        spokenInResult: [String: Int]) -> Bool {
        for (number, count) in original where (result[number] ?? 0) < count { return false }
        for (number, count) in result {
            let extra = count - (original[number] ?? 0)
            if extra > max(0, (spoken[number] ?? 0) - (spokenInResult[number] ?? 0)) { return false }
        }
        return true
    }
}
