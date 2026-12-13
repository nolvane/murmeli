import Foundation

/// Which voice reads aloud, and how fast (#202, D-104): the pure decisions, so each is tested without a voice.
extension ReadAloud {

    /// An installed voice as the settings and the pick need it.
    public struct Voice: Equatable, Sendable, Identifiable {
        public let identifier: String
        public let name: String
        /// Such as "de-CH".
        public let language: String
        /// 1 default, 2 enhanced, 3 premium, as `AVSpeechSynthesisVoiceQuality` counts.
        public let quality: Int
        public let isNovelty: Bool

        public var id: String { identifier }

        public init(identifier: String, name: String, language: String, quality: Int, isNovelty: Bool = false) {
            self.identifier = identifier
            self.name = name
            self.language = language
            self.quality = quality
            self.isNovelty = isNovelty
        }

        /// The language without its region: "de" for "de-CH".
        public var baseLanguage: String { Self.base(of: language) }

        public static func base(of language: String) -> String {
            String(language.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
        }

        /// How natural it sounds: quality first, then within a quality the fuller voice files (a Siri voice before a
        /// compact one, a compact before a super-compact one, the old synthesized ones last).
        var rank: Int {
            let id = identifier.lowercased()
            let kind = id.contains(".siri.") ? 4 : id.contains("premium") ? 3 : id.contains("enhanced") ? 3
                : id.contains("super-compact") ? 1 : id.contains("eloquence") ? 0 : 2
            return quality * 10 + kind
        }
    }

    /// The speed of reading, as `AVSpeechUtterance.rate` counts it: 0.5 is the system's normal speed (today's).
    public static let rateRange: ClosedRange<Double> = 0.35...0.65
    public static let defaultRate = 0.5

    public static func clampedRate(_ rate: Double) -> Double {
        guard rate.isFinite else { return defaultRate }
        return min(max(rate, rateRange.lowerBound), rateRange.upperBound)
    }

    /// The voices offered for a language, the most natural first: no novelty voices, each name once per region (the
    /// fullest of its files).
    public static func voices(for base: String, in all: [Voice]) -> [Voice] {
        let base = Voice.base(of: base)
        var best: [String: Voice] = [:]
        for voice in all where !voice.isNovelty && voice.baseLanguage == base {
            let key = voice.name + "|" + voice.language
            if let kept = best[key], kept.rank >= voice.rank { continue }
            best[key] = voice
        }
        return best.values.sorted {
            $0.rank != $1.rank ? $0.rank > $1.rank
                : $0.name != $1.name ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                : $0.language < $1.language
        }
    }

    /// The voice that reads a text in `voiceLanguage` (from `voiceLanguage(for:voiceLanguages:)`): the one chosen for
    /// the language while it is installed, else the most natural one, the Mac's region and then the language's home
    /// region first among equals. Nil without a voice for the language, so the system's default voice reads.
    /// - Parameter chosen: per base language ("de"), the identifier chosen in Settings.
    public static func voice(for voiceLanguage: String?, chosen: [String: String], voices all: [Voice],
                             preferredRegions: [String] = []) -> Voice? {
        guard let voiceLanguage else { return nil }
        let base = Voice.base(of: voiceLanguage)
        let candidates = voices(for: base, in: all)
        if let id = chosen[base], let voice = candidates.first(where: { $0.identifier == id }) { return voice }
        guard let top = candidates.first?.rank else { return nil }
        let best = candidates.filter { $0.rank == top }
        func region(_ voice: Voice) -> String { voice.language.split(whereSeparator: { $0 == "-" || $0 == "_" }).last.map { String($0).uppercased() } ?? "" }
        for wanted in preferredRegions.map({ $0.uppercased() }) {
            if let voice = best.first(where: { region($0) == wanted }) { return voice }
        }
        if let voice = best.first(where: { $0.language.lowercased() == voiceLanguage.lowercased() }) { return voice }
        if let voice = best.first(where: { region($0) == base.uppercased() }) { return voice }
        return best.first
    }

    /// Whether a language has only plain voices, so Settings points to the free, more natural ones.
    public static func onlyPlainVoices(for base: String, in all: [Voice]) -> Bool {
        let offered = voices(for: base, in: all)
        return !offered.isEmpty && offered.allSatisfy { $0.quality <= 1 }
    }

    /// A short sentence a voice reads as its sample, in the voice's language; other languages read their own name.
    public static func sample(for base: String) -> String {
        switch Voice.base(of: base) {
        case "de": return "Hallo, so klingt diese Stimme, wenn Murmeli dir etwas vorliest."
        case "en": return "Hello, this is how this voice sounds when Murmeli reads to you."
        case "fr": return "Bonjour, voici comment cette voix vous lit vos textes avec Murmeli."
        case "it": return "Ciao, ecco come questa voce ti legge i testi con Murmeli."
        case "es": return "Hola, así suena esta voz cuando Murmeli te lee un texto."
        default:
            let code = Voice.base(of: base)
            return Locale(identifier: code).localizedString(forLanguageCode: code) ?? code
        }
    }
}
