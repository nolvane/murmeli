import Foundation
import Testing
@testable import MurmeliKit

/// Titles of voice notes by the rewriting model (#85, D-42).
struct NoteTitleTests {
    private let note = "Please send the quarterly report to the whole team before Friday, and ask Anna about the 3 open points."

    @Test func promptHasTheRulesExamplesAndTheNote() throws {
        let prompt = try #require(NoteTitle.chatML(for: note, language: "en"))
        #expect(prompt.hasPrefix("<|im_start|>system\nYou write a short title for a voice note written in English."))
        #expect(prompt.contains("<note>Remember to renew the parking permit"))
        #expect(prompt.contains("<|im_start|>assistant\nRenew the parking permit<|im_end|>"))
        #expect(prompt.hasSuffix("<|im_start|>user\n<note>\(note)</note><|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"))
        let german = try #require(NoteTitle.chatML(for: "Pneus wechseln", language: "de"))
        #expect(german.contains("written in German"))
        #expect(german.contains("Garage anrufen wegen Pneuwechsel"))
    }

    @Test func onlyRewritingLanguagesGetAModelTitle() {
        for language in ["de", "fr", "it", "en"] {
            #expect(NoteTitle.supports(language))
            #expect(NoteTitle.fixedPart(language: language) != nil)
        }
        #expect(!NoteTitle.supports("es"))
        #expect(!NoteTitle.supports(nil))
        #expect(NoteTitle.chatML(for: note, language: "es") == nil)
    }

    @Test func fixedPartIsThePromptBeforeTheNote() throws {
        let prompt = try #require(NoteTitle.chatML(for: note, language: "fr"))
        let fixed = try #require(NoteTitle.fixedPart(language: "fr"))
        #expect(prompt.hasPrefix(fixed))
        #expect(RewritePrompt.split(prompt).fixed == fixed)
    }

    @Test func aLongNoteSendsOnlyItsStart() throws {
        let long = (1...1000).map { "word\($0)" }.joined(separator: " ")
        let prompt = try #require(NoteTitle.chatML(for: long, language: "en"))
        #expect(prompt.contains("word300</note>"))
        #expect(!prompt.contains("word301"))
    }

    @Test func titleIsCleanedOfQuotesAndAPeriod() {
        #expect(NoteTitle.accept("  \"Quarterly report for the team.\" ", note: note) == "Quarterly report for the team")
        #expect(NoteTitle.accept("**Report and open points**", note: note) == "Report and open points")
        #expect(NoteTitle.accept("« Rapport trimestriel »", note: note) == "Rapport trimestriel")
        #expect(NoteTitle.accept("The 3 open points", note: note) == "The 3 open points")
    }

    @Test func aReplyThatIsNoTitleIsRefused() {
        #expect(NoteTitle.accept("", note: note) == nil)
        #expect(NoteTitle.accept("  .  ", note: note) == nil)
        #expect(NoteTitle.accept("Quarterly report\nSend it before Friday", note: note) == nil)
        #expect(NoteTitle.accept("Send the quarterly report to the whole team before Friday please", note: note) == nil)
        #expect(NoteTitle.accept(String(repeating: "Quarterlyreport", count: 5), note: note) == nil)
        #expect(NoteTitle.accept("Report due on the 12th", note: note) == nil) // a number not in the note
        #expect(NoteTitle.accept("I'm sorry, I can't", note: note) == nil)
        #expect(NoteTitle.accept("<note>Report</note>", note: note) == nil)
    }

    @Test func theWholeNoteAgainIsNoTitleButAShortNoteIsItsOwn() {
        let longer = "Call the garage tomorrow about the tyres and the wipers"
        #expect(NoteTitle.accept(longer, note: longer + ".") == nil)
        #expect(NoteTitle.accept("Call the garage", note: "Call the garage.") == "Call the garage")
    }

    @Test func runUsesTheModelsTitle() async {
        let title = await NoteTitle.run(note, language: "en") { prompt in
            #expect(prompt.contains(note))
            return "Quarterly report for the team."
        }
        #expect(title == .titled("Quarterly report for the team"))
        #expect(title.title == "Quarterly report for the team")
    }

    @Test func aColonStaysInTheTitleButNotInTheFileName() {
        let title = NoteTitle.accept("Achtung: Treppe frisch gestrichen", note: "Achtung, die Treppe ist frisch gestrichen.")
        #expect(title == "Achtung: Treppe frisch gestrichen")
        let date = Date(timeIntervalSince1970: 1_796_649_120)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        #expect(VoiceNote.fileName(date: date, title: title ?? "", number: 1, calendar: calendar)
                == "2026-12-07 14.12 Achtung Treppe frisch gestrichen.md")
    }

    @Test func onlyShorterNotesAreRewrittenInAStyle() {
        #expect(NoteTitle.rewritesInStyle(note))
        #expect(NoteTitle.rewritesInStyle(Array(repeating: "word", count: 150).joined(separator: " ")))
        #expect(!NoteTitle.rewritesInStyle(Array(repeating: "word", count: 151).joined(separator: " ")))
    }

    @Test func runGivesNothingWhenTheModelFailsIsSlowOrTheLanguageIsMissing() async {
        struct Broken: Error {}
        #expect(await NoteTitle.run(note, language: "en") { _ in throw Broken() } == .failed)
        let slow = await NoteTitle.run(note, language: "en", timeLimit: .milliseconds(50)) { _ in
            try await Task.sleep(for: .seconds(5))
            return "Too late"
        }
        #expect(slow == .timedOut)
        let called = Called()
        #expect(await NoteTitle.run(note, language: "es") { _ in called.set(); return "Título" } == .unsupportedLanguage)
        #expect(await NoteTitle.run(note, language: nil) { _ in called.set(); return "Title" } == .unsupportedLanguage)
        #expect(!called.value)
        #expect(await NoteTitle.run(note, language: "en") { _ in "Report due on the 12th" } == .rejected)
    }

    private final class Called: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false
        var value: Bool { lock.withLock { flag } }
        func set() { lock.withLock { flag = true } }
    }
}
