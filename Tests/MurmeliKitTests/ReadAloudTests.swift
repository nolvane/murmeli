import Testing
@testable import MurmeliKit

@Suite("Read aloud (#132, D-72)")
struct ReadAloudTests {

    @Test("Selected text is read, trimmed; nothing selected is refused (AC3, AC10)")
    func selection() {
        #expect(ReadAloud.check(selection: "  Hello there \n", bundleID: "com.apple.TextEdit", ownBundleID: "me",
                                secureField: false) == .success("Hello there"))
        #expect(ReadAloud.check(selection: nil, bundleID: "com.apple.TextEdit", ownBundleID: "me",
                                secureField: false) == .failure(.nothingSelected))
        #expect(ReadAloud.check(selection: " \n\t", bundleID: "com.apple.TextEdit", ownBundleID: "me",
                                secureField: false) == .failure(.nothingSelected))
    }

    @Test("Password fields, password apps and Murmeli itself are never read (AC11)")
    func protected() {
        #expect(ReadAloud.check(selection: "secret", bundleID: "com.apple.TextEdit", ownBundleID: "me",
                                secureField: true) == .failure(.protected))
        for app in ScreenTextPolicy.excludedApps {
            #expect(ReadAloud.check(selection: "secret", bundleID: app, ownBundleID: "me", secureField: false)
                    == .failure(.protected))
        }
        // Murmeli's own window says so instead of naming passwords; a password field in it stays protected.
        #expect(ReadAloud.check(selection: "text", bundleID: "me", ownBundleID: "me", secureField: false)
                == .failure(.ownApp))
        #expect(ReadAloud.check(selection: "text", bundleID: "me", ownBundleID: "me", secureField: true)
                == .failure(.protected))
    }

    @Test("A copy marked as concealed is never used (AC5)")
    func concealed() {
        #expect(!ReadAloud.mayUseCopy(itemTypes: [["public.utf8-plain-text", ClipboardRestore.concealedType]]))
        #expect(ReadAloud.mayUseCopy(itemTypes: [["public.utf8-plain-text"]]))
    }

    @Test("Each language gets a voice of its own language, the Mac's region first; none means the default (AC9)")
    func voices() {
        let voices = ["de-DE", "de-CH", "en-GB", "en-US", "fr-FR", "fr-CA", "it-IT", "es-ES"]
        #expect(ReadAloud.voiceLanguage(for: "Bitte schick mir den Bericht bis Freitag, danke vielmals.",
                                        voiceLanguages: voices, preferredRegions: ["CH"]) == "de-CH")
        #expect(ReadAloud.voiceLanguage(for: "Pourriez-vous m'envoyer le rapport avant vendredi, s'il vous plaît ?",
                                        voiceLanguages: voices, preferredRegions: ["CH"]) == "fr-FR")
        #expect(ReadAloud.voiceLanguage(for: "Puoi mandarmi il rapporto entro venerdì, per favore?",
                                        voiceLanguages: voices) == "it-IT")
        #expect(ReadAloud.voiceLanguage(for: "¿Puedes enviarme el informe antes del viernes, por favor?",
                                        voiceLanguages: voices) == "es-ES")
        #expect(ReadAloud.voiceLanguage(for: "Could you send me the report by Friday, please?",
                                        voiceLanguages: voices, preferredRegions: ["GB"]) == "en-GB")
        #expect(ReadAloud.voiceLanguage(for: "Puoi mandarmi il rapporto entro venerdì, per favore?",
                                        voiceLanguages: ["en-US"]) == nil)
    }
}
