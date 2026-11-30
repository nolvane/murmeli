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

    @Test("A new installation starts with no languages, so any language is detected")
    func newInstallLanguagesEmpty() {
        let resolved = SettingDefault.resolve(stored: [String]?.none, isFirstLaunch: true,
                                              legacy: { ["de-CH", "en"] }, current: [])
        #expect(resolved.value.isEmpty)
        #expect(resolved.save)
    }

    @Test("An update from 1.0.0 keeps the languages macOS gave it")
    func updateKeepsMacOSLanguages() {
        let resolved = SettingDefault.resolve(stored: [String]?.none, isFirstLaunch: false,
                                              legacy: { SpeechLanguages.defaults(preferredLanguages: ["de-CH", "en-CH"],
                                                                                 regionCode: "CH") },
                                              current: [])
        #expect(resolved.value == ["de-CH", "en"])
        #expect(resolved.save)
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
