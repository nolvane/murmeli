import Foundation
import Testing
@testable import MurmeliKit

@Suite("Defaults on new and existing installations", .timeLimit(.minutes(1)))
struct SettingDefaultTests {

    @Test("A new installation types at 60 words per minute and keeps it after a restart")
    func newInstallTypingSpeed() {
        let first = SettingDefault.resolve(stored: Int?.none, isFirstLaunch: true,
                                           legacy: { DictationStats.legacyTypingWordsPerMinute },
                                           current: DictationStats.defaultTypingWordsPerMinute)
        #expect(first.value == 60)
        #expect(first.save)
        // The second launch finds the saved value.
        let second = SettingDefault.resolve(stored: first.value, isFirstLaunch: false,
                                            legacy: { DictationStats.legacyTypingWordsPerMinute },
                                            current: DictationStats.defaultTypingWordsPerMinute)
        #expect(second.value == 60)
        #expect(!second.save)
    }

    @Test("An update from 1.0.0 keeps 40 words per minute when it was never set")
    func updateKeepsOldTypingSpeed() {
        let resolved = SettingDefault.resolve(stored: Int?.none, isFirstLaunch: false,
                                              legacy: { DictationStats.legacyTypingWordsPerMinute },
                                              current: DictationStats.defaultTypingWordsPerMinute)
        #expect(resolved.value == 40)
        #expect(resolved.save)
    }

    // D-24: a new installation starts with the Mac's languages, saved once.
    @Test("A new installation on a Swiss Mac starts with German (Swiss) and English and keeps them")
    func newInstallSwissMac() {
        let first = SpeechLanguages.initial(stored: nil, isFirstLaunch: true,
                                            preferredLanguages: ["de-CH", "en-CH"], regionCode: "CH")
        #expect(first.value == ["de-CH", "en"])
        #expect(first.save)
        // The second launch finds the saved list.
        let second = SpeechLanguages.initial(stored: first.value, isFirstLaunch: false,
                                             preferredLanguages: ["de-CH", "en-CH"], regionCode: "CH")
        #expect(second.value == ["de-CH", "en"])
        #expect(!second.save)
    }

    @Test("A new installation on a German Mac starts with standard German and English")
    func newInstallGermanMac() {
        let resolved = SpeechLanguages.initial(stored: nil, isFirstLaunch: true,
                                               preferredLanguages: ["de-DE", "en-US"], regionCode: "DE")
        #expect(resolved.value == ["de", "en"])
        #expect(resolved.save)
    }

    @Test("A new installation on a Mac without a supported language starts with any language")
    func newInstallUnsupportedMac() {
        let resolved = SpeechLanguages.initial(stored: nil, isFirstLaunch: true,
                                               preferredLanguages: ["ja-JP"], regionCode: "JP")
        #expect(resolved.value.isEmpty)
        #expect(resolved.save)
    }

    @Test("An update from 1.0.0 keeps the languages macOS gave it")
    func updateKeepsMacOSLanguages() {
        let resolved = SpeechLanguages.initial(stored: nil, isFirstLaunch: false,
                                               preferredLanguages: ["de-CH", "en-CH"], regionCode: "CH")
        #expect(resolved.value == ["de-CH", "en"])
        #expect(resolved.save)
    }

    @Test("A saved language list wins, also an emptied one, and unknown codes are dropped")
    func storedLanguagesWin() {
        let emptied = SpeechLanguages.initial(stored: [], isFirstLaunch: false,
                                              preferredLanguages: ["de-CH", "en-CH"], regionCode: "CH")
        #expect(emptied.value.isEmpty)
        #expect(!emptied.save)
        let chosen = SpeechLanguages.initial(stored: ["fr", "xx", "it"], isFirstLaunch: false,
                                             preferredLanguages: ["de-CH"], regionCode: "CH")
        #expect(chosen.value == ["fr", "it"])
        #expect(!chosen.save)
    }

    @Test("What you chose stays, also an emptied language list")
    func storedValueWins() {
        let speed = SettingDefault.resolve(stored: 85, isFirstLaunch: false, legacy: { 40 }, current: 60)
        #expect(speed.value == 85)
        #expect(!speed.save)
        let languages = SettingDefault.resolve(stored: [String](), isFirstLaunch: false,
                                               legacy: { ["de-CH", "en"] }, current: [])
        #expect(languages.value.isEmpty)
        #expect(!languages.save)
    }
}
