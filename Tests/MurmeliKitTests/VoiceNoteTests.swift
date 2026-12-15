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

    // The main window's notes list (#118, D-54): date and title read back from the name, newest first.
    @Test func nameIsReadBackAsDateAndTitle() throws {
        let note = try #require(VoiceNote.parse(fileName: "2026-12-07 14.12 Call the garage.md", calendar: calendar))
        #expect(note.date == date)
        #expect(note.title == "Call the garage")
        #expect(VoiceNote.parse(fileName: "2026-12-07 14.12 Call the garage 3.md", calendar: calendar)?.title
                == "Call the garage 3")
        #expect(VoiceNote.parse(fileName: "2026-12-07 14.12 v1.2 Plan.md", calendar: calendar)?.title == "v1.2 Plan")
        #expect(VoiceNote.parse(fileName: "readme.md", calendar: calendar) == nil)
        #expect(VoiceNote.parse(fileName: "2026-12-07 Note.md", calendar: calendar) == nil)
        #expect(VoiceNote.parse(fileName: "2026-13-40 25.99 Not a date.md", calendar: calendar) == nil)
        // Every name `fileName` makes reads back to its title and minute.
        let name = VoiceNote.fileName(date: date, title: "Einkauf für Samstag", number: 1, calendar: calendar)
        #expect(VoiceNote.parse(fileName: name, calendar: calendar)?.title == "Einkauf für Samstag")
    }

    @Test func notesAreListedNewestFirst() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let files: [(name: String, created: Date)] = [
            ("2026-12-07 14.12 Call.md", t), ("2026-12-08 09.00 Later.md", t.addingTimeInterval(-500)),
            ("2026-12-07 14.12 Call 2.md", t.addingTimeInterval(20)), ("notes.txt", t.addingTimeInterval(99)),
            ("2026-12-01 08.00 Early.md", t.addingTimeInterval(900)),
        ]
        let listed = VoiceNote.listed(files, calendar: calendar)
        #expect(listed.map(\.fileName) == [
            "2026-12-08 09.00 Later.md", "2026-12-07 14.12 Call 2.md", "2026-12-07 14.12 Call.md",
            "2026-12-01 08.00 Early.md",
        ])
        #expect(listed.first?.title == "Later")
        #expect(VoiceNote.listed([], calendar: calendar).isEmpty)
    }

    /// A note brought back next to one of the same name keeps both (#216, D-114, AC7).
    @Test func aTakenNameGetsANumberBeforeItsEnding() {
        let url = URL(fileURLWithPath: "/tmp/Notes/2026-12-07 14.12 Call.md")
        #expect(VoiceNote.numbered(url, 1) == url)
        #expect(VoiceNote.numbered(url, 2).lastPathComponent == "2026-12-07 14.12 Call 2.md")
        #expect(VoiceNote.numbered(url, 3).deletingLastPathComponent() == url.deletingLastPathComponent())
        #expect(VoiceNote.numbered(URL(fileURLWithPath: "/tmp/Notes/Plain"), 2).lastPathComponent == "Plain 2")
    }

    @Test func contentIsTheTextWithAFinalLineBreak() {
        #expect(VoiceNote.content("Erste Zeile\nZweite") == "Erste Zeile\nZweite\n")
        #expect(VoiceNote.content("Text\n") == "Text\n")
    }
}
