import Foundation

/// The checks an edit by voice needs on top of a rewrite's (#78, D-48), found by the model test of #101 (D-48): times
/// of day in words, place names a translation writes in its own language, and the formal address that "more
/// formal" asks for. Used only with a spoken instruction, so rewriting by app checks as before.
enum EditChecks {

    // MARK: - Times of day

    /// The times of day a text names, in minutes of a 12-hour clock, counted: "halb zehn" and "9:30" and "half past
    /// nine" are the same time. Digits with a colon or "h" ("9:30", "8h", "21.30 Uhr"), and in words the forms
    /// people say: "halb zehn", "Viertel nach acht", "um acht Uhr", "huit heures et demie", "alle otto e mezza",
    /// "half past nine", "quarter to ten", "nine o'clock", "midi", "mezzogiorno".
    static let digitTimePatterns = [
        #"(?<![\d.,'’:])(\d{1,2})[:h](\d{2})(?![\d])"#,
        #"(?<![\d.,'’:])(\d{1,2})\.(\d{2})\s?(?:uhr|h\b)"#,
        #"(?<![\d.,'’:])(\d{1,2})\s?(?:uhr|h|heures?|o'clock|o’clock|am|pm|a\.m\.|p\.m\.)(?![\p{L}\d])"#,
    ]

    /// The text without its times of day in digits, for the number check of an edit: the time check compares
    /// those ("halb zehn" may become "9:30").
    static func withoutDigitTimes(_ text: String) -> String {
        var result = text
        for pattern in digitTimePatterns {
            result = result.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return result
    }

    static func times(in text: String, language: String) -> [Int: Int] {
        let (digits, words) = parsedTimes(in: text, language: language)
        return words.merging(twelveHour(digits)) { $0 + $1 }
    }

    /// Minutes of a 24-hour day folded to a 12-hour clock, counted.
    static func twelveHour(_ times: [Int: Int]) -> [Int: Int] {
        times.reduce(into: [:]) { $0[$1.key % 720, default: 0] += $1.value }
    }

    /// The times of day of a text: in digits as written, in minutes of a 24-hour day ("15 Uhr" is 15:00, "3 pm"
    /// too, "3 Uhr" is 3:00), and in words in minutes of a 12-hour clock, since "halb zehn" may be either.
    static func parsedTimes(in text: String, language: String) -> (digits: [Int: Int], words: [Int: Int]) {
        var digitCounts: [Int: Int] = [:]
        var counts: [Int: Int] = [:]
        func add(_ hour: Int, _ minute: Int) {
            guard (0...24).contains(hour), (0..<60).contains(minute) else { return }
            counts[((hour % 12) * 60 + minute + 720) % 720, default: 0] += 1
        }
        func addDigits(_ hour: Int, _ minute: Int) {
            guard (0...24).contains(hour), (0..<60).contains(minute) else { return }
            digitCounts[(hour % 24) * 60 + minute, default: 0] += 1
        }
        let lower = text.lowercased()
        // Digits: "9:30", "9.30 Uhr", "21h30", "8h", "8 h", "10 Uhr", "7 o'clock", "7 am".
        let digitPatterns = digitTimePatterns
        var taken: [Range<String.Index>] = []
        for pattern in digitPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
                guard let range = Range(match.range, in: lower), !taken.contains(where: { $0.overlaps(range) }),
                      let hourRange = Range(match.range(at: 1), in: lower), let hour = Int(lower[hourRange]) else { continue }
                var minute = 0
                if match.numberOfRanges > 2, let minuteRange = Range(match.range(at: 2), in: lower) {
                    minute = Int(lower[minuteRange]) ?? 0
                }
                taken.append(range)
                let written = lower[range]
                if hour < 12, written.hasSuffix("pm") || written.hasSuffix("p.m.") { addDigits(hour + 12, minute) }
                else if hour == 12, written.hasSuffix("am") || written.hasSuffix("a.m.") {
                    addDigits(0, minute)
                } else { addDigits(hour, minute) }
            }
        }
        // Words.
        guard let words = SpokenNumbers.simple[language] else { return (digitCounts, counts) }
        let tokens = lower.replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && $0 != "'" }).map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
        func number(at index: Int) -> (Int, Int)? {
            guard index >= 0, index < tokens.count else { return nil }
            return SpokenNumbers.cardinal(tokens, at: index, words: words, language: language)
        }
        func token(_ index: Int) -> String { index >= 0 && index < tokens.count ? tokens[index] : "" }
        var index = 0
        while index < tokens.count {
            let word = tokens[index]
            switch language {
            case "de":
                if word == "halb", let (hour, next) = number(at: index + 1) { add(hour - 1, 30); index = next; continue }
                if word == "viertel", ["nach", "vor"].contains(token(index + 1)), let (hour, next) = number(at: index + 2) {
                    token(index + 1) == "nach" ? add(hour, 15) : add(hour - 1, 45); index = next; continue
                }
                if word == "dreiviertel", let (hour, next) = number(at: index + 1) { add(hour - 1, 45); index = next; continue }
                if let (hour, next) = number(at: index), token(next) == "uhr" {
                    if let (minute, after) = number(at: next + 1), minute < 60 { add(hour, minute); index = after }
                    else { add(hour, 0); index = next + 1 }
                    continue
                }
                if word == "um", let (hour, next) = number(at: index + 1), hour <= 24, !["prozent", "franken", "euro", "tage", "wochen", "monate", "jahre", "stunden", "minuten", "stück", "stuck"].contains(token(next)) {
                    add(hour, 0); index = next; continue
                }
            case "en":
                if ["half", "quarter"].contains(word), ["past", "to"].contains(token(index + 1)),
                   let (hour, next) = number(at: index + 2) {
                    let minutes = word == "half" ? 30 : 15
                    token(index + 1) == "past" ? add(hour, minutes) : add(hour - 1, 60 - minutes); index = next; continue
                }
                if let (hour, next) = number(at: index), ["o'clock", "oclock"].contains(token(next)) {
                    add(hour, 0); index = next + 1; continue
                }
                if word == "noon" || word == "midday" { add(12, 0) }
                if word == "midnight" { add(0, 0) }
            case "fr":
                var hour: Int?
                var next = index + 1
                if word == "midi", token(index - 1) != "après" && token(index - 1) != "apres" { hour = 12 }
                else if word == "minuit" { hour = 0 }
                else if let (h, n) = number(at: index), ["heure", "heures"].contains(token(n)) { hour = h; next = n + 1 }
                if let hour {
                    var minute = 0, back = false
                    if token(next) == "et", ["demie", "demi"].contains(token(next + 1)) { minute = 30; next += 2 }
                    else if token(next) == "et", token(next + 1) == "quart" { minute = 15; next += 2 }
                    else if token(next) == "moins", token(next + 1) == "le", token(next + 2) == "quart" { minute = 45; back = true; next += 3 }
                    else if token(next) == "moins", token(next + 1) == "quart" { minute = 45; back = true; next += 2 }
                    else if hour != 12 || word != "midi", let (m, after) = number(at: next), m < 60 { minute = m; next = after }
                    add(back ? hour - 1 : hour, minute); index = next; continue
                }
            case "it":
                if word == "mezzogiorno" { add(12, 0) }
                if word == "mezzanotte" { add(0, 0) }
                if ["alle", "le", "verso", "dalle", "delle"].contains(word) || word == "l'una",
                   let (hour, next0) = (word == "l'una" ? (1, index + 1) : number(at: index + 1)), hour <= 24 {
                    var next = next0, minute = 0, back = false
                    if token(next) == "e", ["mezza", "mezzo"].contains(token(next + 1)) { minute = 30; next += 2 }
                    else if token(next) == "e", token(next + 1) == "un", token(next + 2) == "quarto" { minute = 15; next += 3 }
                    else if token(next) == "meno", token(next + 1) == "un", token(next + 2) == "quarto" { minute = 45; back = true; next += 3 }
                    else if token(next) == "e", let (m, after) = number(at: next + 1), m < 60 { minute = m; next = after }
                    else if word == "le" {
                        index += 1; continue
                    }
                    add(back ? hour - 1 : hour, minute); index = next; continue
                }
            default:
                break
            }
            index += 1
        }
        return (digitCounts, counts.filter { $0.value > 0 })
    }

    /// True when the edit names other times of day than the text: one lost, changed or added ("halb zehn"
    /// became "zehn" or "half past ten"), or one in digits written as another in digits ("15 Uhr" as "3 Uhr").
    /// A time the instruction names may come, go or take the place of one of the text's; the others stay.
    static func timeChanged(original: String, result: String, language: String, target: String,
                            instruction: String) -> Bool {
        let had = parsedTimes(in: original, language: language)
        let has = parsedTimes(in: result, language: target)
        let hadTimes = had.words.merging(twelveHour(had.digits)) { $0 + $1 }
        let hasTimes = has.words.merging(twelveHour(has.digits)) { $0 + $1 }
        let named = Set(times(in: instruction, language: language).keys)
            .union(times(in: instruction, language: target).keys)
        var lost = 0, namedGained = 0
        for key in Set(hadTimes.keys).union(hasTimes.keys) {
            let before = hadTimes[key] ?? 0, after = hasTimes[key] ?? 0
            if named.contains(key) { namedGained += after - before; continue }
            if after > before { return true }
            if after < before { lost += before - after; continue }
            // As many times on the clock: a time in digits may only become words and back, never other digits.
            let hadDigits = had.digits.filter { $0.key % 720 == key }, hasDigits = has.digits.filter { $0.key % 720 == key }
            let gone = hadDigits.reduce(0) { $0 + max(0, $1.value - (hasDigits[$1.key] ?? 0)) }
            let come = hasDigits.reduce(0) { $0 + max(0, $1.value - (hadDigits[$1.key] ?? 0)) }
            if gone > (has.words[key] ?? 0) || come > (had.words[key] ?? 0) { return true }
        }
        return lost > max(0, namedGained)
    }

    // MARK: - Place names in another language

    /// Names of places in German, French, Italian and English, folded (no accents, lower case). A translation may
    /// write any of a group for another.
    static let placeNames: [[String]] = [
        ["zurich", "zurigo"], ["zurichsee", "lake zurich", "lac de zurich", "lago di zurigo"],
        ["genf", "geneve", "geneva", "ginevra"], ["genfersee", "lake geneva", "lac leman", "lago lemano"],
        ["bern", "berne", "berna"], ["basel", "bale", "basle", "basilea"], ["luzern", "lucerne", "lucerna"],
        ["vierwaldstattersee", "lake lucerne", "lac des quatre-cantons", "lago dei quattro cantoni"],
        ["winterthur", "winterthour"], ["neuenburg", "neuchatel"], ["freiburg", "fribourg", "friburgo"],
        ["st. gallen", "sankt gallen", "saint-gall", "san gallo", "st gallen"], ["solothurn", "soleure", "soletta"],
        ["tessin", "ticino"], ["graubunden", "grisons", "grigioni"], ["wallis", "valais", "vallese"],
        ["schweiz", "suisse", "svizzera", "switzerland"], ["deutschland", "allemagne", "germania", "germany"],
        ["italien", "italie", "italia", "italy"], ["frankreich", "france", "francia"],
        ["osterreich", "autriche", "austria"], ["munchen", "munich", "monaco di baviera"],
        ["mailand", "milan", "milano"], ["rom", "rome", "roma"], ["wien", "vienne", "vienna"],
        ["venedig", "venise", "venezia", "venice"], ["florenz", "florence", "firenze"],
        ["bodensee", "lake constance", "lac de constance", "lago di costanza"],
        ["lago maggiore", "lac majeur", "langensee"], ["genua", "genes", "genova", "genoa"],
    ]

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// True when the result has the place under any of its names.
    static func hasPlace(_ word: String, in result: String) -> Bool {
        let folded = fold(word)
        guard let group = placeNames.first(where: { $0.contains(folded) }) else { return false }
        let text = fold(result)
        return group.contains { name in
            text.range(of: "(?<![\\p{L}])" + NSRegularExpression.escapedPattern(for: name) + "(?![\\p{L}])",
                       options: .regularExpression) != nil
        }
    }

    // MARK: - Formal address

    /// Words of an instruction that ask for the formal address or a formal tone.
    static let formalWords: Set<String> = [
        "formell", "formeller", "formelle", "formellen", "formal", "formaler", "formale", "formalen", "förmlich",
        "förmlicher", "hoflich", "hoflicher", "siezen", "formel", "formelle", "formellement", "poli", "polie",
        "vouvoie", "vouvoyer", "formali", "formalmente", "cortese", "formally", "polite", "politer",
    ]

    /// True when the instruction asks for a formal text.
    static func asksFormal(_ instruction: String) -> Bool {
        fold(instruction).split(whereSeparator: { !$0.isLetter }).contains { formalWords.contains(String($0)) }
    }

    /// Familiar address per language: pronouns and greetings that a formal text never has.
    static let familiarWords: [String: Set<String>] = [
        "de": ["du", "dich", "dir", "dein", "deine", "deinen", "deinem", "deiner", "deines", "euch", "euer", "eure",
               "euren", "eurem", "eurer", "hey", "hoi", "tschuss"],
        "fr": ["tu", "te", "toi", "ton", "ta", "tes", "t", "salut"],
        "it": ["tu", "ti", "tuo", "tua", "tuoi", "tue", "ciao"],
    ]

    /// True when a text that should be formal still addresses the reader familiarly ("Weisst du", "Ciao … tu").
    static func staysFamiliar(_ result: String, language: String) -> Bool {
        guard let familiar = familiarWords[language] else { return false }
        return fold(result).split(whereSeparator: { !$0.isLetter }).contains { familiar.contains(String($0)) }
    }
}
