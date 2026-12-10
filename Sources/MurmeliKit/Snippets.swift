import Foundation

/// Snippets (#108, D-56): a stored text pasted when the whole dictation is its trigger phrase, with `{date}` and
/// `{time}` filled in.
public enum Snippets {

    /// The text to paste instead of `cleaned`, filled in, or nil when no snippet fires: never for a voice note, which
    /// is saved as said (AC13). A snippet skips rewriting and translation and is pasted as written.
    public static func paste(for cleaned: String, in dictionary: UserDictionary, swissSpelling: Bool = false,
                             isNote: Bool = false, now: Date = Date(), locale: Locale = .current,
                             timeZone: TimeZone = .current) -> String? {
        guard !isNote, let snippet = match(cleaned, in: dictionary, swissSpelling: swissSpelling) else { return nil }
        return fill(snippet.text, now: now, locale: locale, timeZone: timeZone)
    }

    /// The snippet whose trigger is the whole `cleaned` dictation, ignoring case, punctuation, hyphens and spaces. The trigger
    /// also counts as your replacements and words would write it, so `email -> E-Mail` doesn't stop "my email".
    public static func match(_ cleaned: String, in dictionary: UserDictionary,
                             swissSpelling: Bool = false) -> DictionarySnippet? {
        guard !dictionary.snippets.isEmpty else { return nil }
        // Joined, so "e-mail" and "email" are the same phrase.
        let said = words(cleaned).joined()
        guard !said.isEmpty else { return nil }
        // Only the rules can change a phrase's words (dictionary words only change case), so the clean-up runs only
        // for a phrase that holds a rule's left side or could change with Swiss spelling: this runs on every dictation,
        // on the main thread (D-31).
        let rules = UserDictionary(replacements: dictionary.replacements)
        return dictionary.snippets.first { snippet in
            if words(snippet.trigger).joined() == said { return true }
            let lowered = snippet.trigger.lowercased()
            let rulesApply = dictionary.replacements.contains { lowered.contains($0.pattern.lowercased()) }
            let swissApplies = swissSpelling && lowered.contains { $0 == "ß" || $0.isNumber }
            guard rulesApply || swissApplies else { return false }
            return words(TextPostProcessor.process(snippet.trigger, dictionary: rules, removeDisfluencies: false,
                                                   swissSpelling: swissSpelling)).joined() == said
        }
    }

    /// The lowercased words of `text`: runs of letters and digits; everything else separates them.
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map(String.init)
    }

    /// `text` with `{date}` and `{time}` (any case) as the date and time of `now` in the region format of `locale`.
    /// Anything else in braces stays as written.
    public static func fill(_ text: String, now: Date = Date(), locale: Locale = .current,
                            timeZone: TimeZone = .current) -> String {
        guard text.contains("{") else { return text }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        let date = Date.FormatStyle(date: .numeric, time: .omitted, locale: locale, calendar: calendar,
                                    timeZone: timeZone)
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar,
                                    timeZone: timeZone)
        return text
            .replacingOccurrences(of: "{date}", with: now.formatted(date), options: .caseInsensitive)
            .replacingOccurrences(of: "{time}", with: now.formatted(time), options: .caseInsensitive)
    }
}
