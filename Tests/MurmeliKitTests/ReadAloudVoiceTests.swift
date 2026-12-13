import Testing
@testable import MurmeliKit

@Suite("Read aloud voices")
struct ReadAloudVoiceTests {
    typealias Voice = ReadAloud.Voice

    private let installed = [
        Voice(identifier: "com.apple.voice.compact.de-DE.Anna", name: "Anna", language: "de-DE", quality: 1),
        Voice(identifier: "com.apple.voice.super-compact.de-DE.Anna", name: "Anna", language: "de-DE", quality: 1),
        Voice(identifier: "com.apple.eloquence.de-DE.Eddy", name: "Eddy", language: "de-DE", quality: 1),
        Voice(identifier: "com.apple.voice.enhanced.de-DE.Anna", name: "Anna (Enhanced)", language: "de-DE", quality: 2),
        Voice(identifier: "com.apple.voice.enhanced.de-CH.Petra", name: "Petra (Enhanced)", language: "de-CH", quality: 2),
        Voice(identifier: "com.apple.voice.premium.de-DE.Helena", name: "Helena (Premium)", language: "de-DE", quality: 3),
        Voice(identifier: "com.apple.speech.synthesis.voice.Bells", name: "Bells", language: "de-DE", quality: 1, isNovelty: true),
        Voice(identifier: "com.apple.voice.compact.fr-FR.Thomas", name: "Thomas", language: "fr-FR", quality: 1),
        Voice(identifier: "com.apple.voice.super-compact.fr-CA.Amelie", name: "Amélie", language: "fr-CA", quality: 1),
        Voice(identifier: "com.apple.voice.compact.it-IT.Alice", name: "Alice", language: "it-IT", quality: 1),
    ]

    @Test("Without a choice, Premium before Enhanced before a plain voice")
    func bestQuality() {
        #expect(ReadAloud.voice(for: "de-DE", chosen: [:], voices: installed)?.name == "Helena (Premium)")
        let noPremium = installed.filter { $0.quality < 3 }
        // Among equal Enhanced voices the Mac's region wins.
        #expect(ReadAloud.voice(for: "de-DE", chosen: [:], voices: noPremium, preferredRegions: ["CH"])?.name == "Petra (Enhanced)")
        #expect(ReadAloud.voice(for: "de-DE", chosen: [:], voices: noPremium, preferredRegions: ["US"])?.name == "Anna (Enhanced)")
    }

    @Test("With only plain voices, the fullest one; without any for the language, the system's default")
    func plainAndNone() {
        // A compact voice before a super-compact one of the same name, and before the old synthesized ones.
        let plain = installed.filter { $0.quality == 1 }
        #expect(ReadAloud.voice(for: "de-DE", chosen: [:], voices: plain)?.identifier == "com.apple.voice.compact.de-DE.Anna")
        // The home region before another (fr-FR before fr-CA) among equals.
        #expect(ReadAloud.voice(for: "fr-FR", chosen: [:], voices: installed)?.name == "Thomas")
        #expect(ReadAloud.voice(for: "es-ES", chosen: [:], voices: installed) == nil)
        #expect(ReadAloud.voice(for: nil, chosen: [:], voices: installed) == nil)
    }

    @Test("Novelty voices are never picked or offered, and each name is offered once per region")
    func novelty() {
        let offered = ReadAloud.voices(for: "de", in: installed)
        #expect(!offered.contains { $0.isNovelty })
        #expect(offered.filter { $0.name == "Anna" }.count == 1)
        #expect(offered.first?.name == "Helena (Premium)")
        let onlyNovelty = [Voice(identifier: "x.Bells", name: "Bells", language: "de-DE", quality: 1, isNovelty: true)]
        #expect(ReadAloud.voice(for: "de-DE", chosen: [:], voices: onlyNovelty) == nil)
        #expect(ReadAloud.voice(for: "de-DE", chosen: ["de": "x.Bells"], voices: onlyNovelty) == nil)
    }

    @Test("A chosen voice reads every text of its language; once removed, the best installed one does")
    func chosen() {
        let choice = ["de": "com.apple.eloquence.de-DE.Eddy"]
        #expect(ReadAloud.voice(for: "de-CH", chosen: choice, voices: installed)?.name == "Eddy")
        #expect(ReadAloud.voice(for: "fr-FR", chosen: choice, voices: installed)?.name == "Thomas")
        let removed = installed.filter { $0.name != "Eddy" }
        #expect(ReadAloud.voice(for: "de-DE", chosen: choice, voices: removed)?.name == "Helena (Premium)")
        // A choice for another language never reads this one.
        #expect(ReadAloud.voice(for: "it-IT", chosen: ["it": "com.apple.voice.compact.fr-FR.Thomas"], voices: installed)?.name == "Alice")
    }

    @Test("A language with only plain voices points to the more natural ones")
    func plainHint() {
        #expect(ReadAloud.onlyPlainVoices(for: "fr", in: installed))
        #expect(!ReadAloud.onlyPlainVoices(for: "de", in: installed))
        // No voice at all: nothing to point from.
        #expect(!ReadAloud.onlyPlainVoices(for: "es", in: installed))
    }

    @Test("The speed stays within its range; the middle is today's speed")
    func rate() {
        #expect(ReadAloud.defaultRate == 0.5)
        #expect(ReadAloud.clampedRate(0.9) == ReadAloud.rateRange.upperBound)
        #expect(ReadAloud.clampedRate(0.1) == ReadAloud.rateRange.lowerBound)
        #expect(ReadAloud.clampedRate(.nan) == ReadAloud.defaultRate)
        #expect((ReadAloud.rateRange.lowerBound + ReadAloud.rateRange.upperBound) / 2 == ReadAloud.defaultRate)
    }
}
