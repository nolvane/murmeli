import Foundation
import Testing
@testable import MurmeliKit

/// Voice notes (#85, D-42).
struct VoiceNoteTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return calendar
    }
    private let date = Date(timeIntervalSince1970: 1_796_649_120) // 2026-12-07 14:12 in Zurich

    @Test func nameStartsWithDateAndTimeThenTheTitle() {
        #expect(VoiceNote.fileName(date: date, title: "Call the garage", number: 1, calendar: calendar)
                == "2026-12-07 14.12 Call the garage.md")
        #expect(VoiceNote.fileName(date: date, title: "Call the garage", number: 3, calendar: calendar)
                == "2026-12-07 14.12 Call the garage 3.md")
    }

    @Test func forbiddenCharactersAndLengthAreCleaned() {
        let name = VoiceNote.fileName(date: date, title: "  ..Plan: A/B \"test\"\nnow?  ", number: 1, calendar: calendar)
        #expect(name == "2026-12-07 14.12 Plan AB test now.md")
        let long = VoiceNote.fileName(date: date, title: String(repeating: "word ", count: 30), number: 1, calendar: calendar)
        #expect(long.count <= "2026-12-07 14.12 ".count + VoiceNote.maxTitleLength + ".md".count)
        #expect(!long.contains("  "))
        #expect(VoiceNote.fileName(date: date, title: "///", number: 1, calendar: calendar) == "2026-12-07 14.12 Note.md")
    }

    @Test func fallbackTitleIsTheFirstWords() {
        #expect(VoiceNote.fallbackTitle(from: "Call the garage about the tyres, then book the train.")
                == "Call the garage about the tyres")
        #expect(VoiceNote.fallbackTitle(from: "Kurz.") == "Kurz")
        let long = VoiceNote.fallbackTitle(from: "Bitte denk daran morgen früh die Unterlagen für die Steuererklärung mitzunehmen und abzugeben")
        #expect(long.count <= 50)
        #expect(!long.hasSuffix(" "))
        #expect(VoiceNote.fallbackTitle(from: "   ") == "")
    }

    @Test func newestNoteIsTheOneCreatedLast() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let files: [(name: String, created: Date)] = [
            ("2026-12-07 14.12 Call.md", t), ("2026-12-07 14.12 Call 2.md", t.addingTimeInterval(20)),
            ("notes.txt", t.addingTimeInterval(99)), ("2026-12-07 readme.md", t.addingTimeInterval(99)),
        ]
        #expect(VoiceNote.newest(files) == "2026-12-07 14.12 Call 2.md")
        #expect(VoiceNote.newest([("readme.md", t)]) == nil)
        #expect(VoiceNote.isNoteName("2026-12-07 14.12 Note.md"))
        #expect(!VoiceNote.isNoteName("2026-12-07 Note.md"))
    }

    @Test func contentIsTheTextWithAFinalLineBreak() {
        #expect(VoiceNote.content("Erste Zeile\nZweite") == "Erste Zeile\nZweite\n")
        #expect(VoiceNote.content("Text\n") == "Text\n")
    }
}
