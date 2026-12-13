import Testing
@testable import MurmeliKit

@Suite struct SettingsSearchTests {
    @Test func everyWordMustBeFoundInTheTitleOrItsSection() {
        #expect(SettingsSearch.matches("sounds", ["Play sounds", "Behavior"]))
        #expect(SettingsSearch.matches("play sou", ["Play sounds", "Behavior"]))
        #expect(SettingsSearch.matches("folder voice", ["Folder", "Voice notes"]))
        #expect(!SettingsSearch.matches("play music", ["Play sounds", "Behavior"]))
    }

    @Test func caseAndAccentsDoNotMatter() {
        #expect(SettingsSearch.matches("worter", ["Wörter aus meinen Korrekturen aufnehmen", "Wörter"]))
        #expect(SettingsSearch.matches("WÖRTER", ["Wörter auf dem Bildschirm nutzen", "Wörter"]))
        #expect(SettingsSearch.matches("traduire", ["Traduire en", "Traduction"]))
        #expect(SettingsSearch.matches("strasse", ["Straße"]))
    }

    @Test func anEmptyOrBlankQueryMatchesNothing() {
        #expect(!SettingsSearch.matches("", ["Play sounds"]))
        #expect(!SettingsSearch.matches("   ", ["Play sounds"]))
        #expect(SettingsSearch.isEmpty("  \n"))
        #expect(!SettingsSearch.isEmpty(" a "))
    }
}
