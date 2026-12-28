import Foundation
import Testing
@testable import MurmeliKit

/// The history exported as one Markdown file (#113, D-55).
struct HistoryExportTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return calendar
    }
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_CH")
    // 2026-12-10 14:05 in Zurich
    private let now = Date(timeIntervalSince1970: 1_796_907_900)

    private func export(_ entries: [DictationHistory.Entry], locale: Locale) -> String {
        HistoryExport.markdown(DictationHistory(entries: entries).entries, title: "Murmeli history", locale: locale,
                               calendar: calendar)
    }

    // US English puts a narrow no-break space (U+202F) before PM.
    @Test func entriesAreGroupedByFullDateNewestFirst() {
        let text = export([
            .init(date: now, text: "Bitte bis Freitag melden.", appName: "Mail"),
            .init(date: now.addingTimeInterval(-3600), text: "Brot und Milch", appName: "Notes"),
            .init(date: now.addingTimeInterval(-86_400), text: "Gestern diktiert", appName: nil),
            .init(date: now.addingTimeInterval(-370 * 86_400), text: "Letztes Jahr", appName: "Slack"),
        ], locale: english)
        #expect(text == """
        # Murmeli history

        ## Thursday, December 10, 2026

        **2:05\u{202F}PM · Mail**

        > Bitte bis Freitag melden.

        **1:05\u{202F}PM · Notes**

        > Brot und Milch

        ## Wednesday, December 9, 2026

        **2:05\u{202F}PM**

        > Gestern diktiert

        ## Friday, December 5, 2025

        **2:05\u{202F}PM · Slack**

        > Letztes Jahr

        """)
    }

    @Test func dictatedTextStaysAsDictated() {
        let text = export([.init(date: now, text: "# Not a heading\n- not a list\n\nSecond paragraph", appName: nil)],
                          locale: english)
        #expect(text.contains("> # Not a heading\n> - not a list\n>\n> Second paragraph\n"))
        let starred = export([.init(date: now, text: "x", appName: "Foo*Bar_Baz")], locale: english)
        #expect(starred.contains("· Foo\\*Bar\\_Baz**"))
        // Windows line breaks count once.
        let crlf = export([.init(date: now, text: "Line one\r\nLine two", appName: nil)], locale: english)
        #expect(crlf.contains("> Line one\n> Line two\n"))
    }

    @Test func datesFollowTheLanguage() {
        let text = export([.init(date: now, text: "Hallo", appName: nil)], locale: german)
        #expect(text.contains("## Donnerstag, 10. Dezember 2026\n"))
        #expect(text.contains("**14:05**\n"))
    }

    @Test("A translated dictation names its languages in the export's language (D-159)")
    func translatedDictation() throws {
        var history = DictationHistory()
        history.add("See you tomorrow.", appName: "Mail", translation: .init(from: "de", to: "en"), at: now, retention: .week)
        let entry = try #require(history.entries.first)
        #expect(HistoryExport.details(of: entry, locale: german, calendar: calendar) == "14:05 · Mail · Deutsch → Englisch")
        #expect(export([entry], locale: german).contains("**14:05 · Mail · Deutsch → Englisch**\n"))
        // Kept in the file; an entry without it, also from an older file, has none.
        let decoded = try JSONDecoder().decode(DictationHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded.entries.first?.translation == .init(from: "de", to: "en"))
        #expect(DictationHistory.Entry(date: now, text: "x", appName: nil).translation == nil)
    }

    @Test func anEmptyHistoryHasOnlyTheTitle() {
        #expect(export([], locale: english) == "# Murmeli history\n")
    }

    @Test func daysGroupConsecutiveEntries() {
        let entries = DictationHistory(entries: [
            .init(date: now, text: "a", appName: nil), .init(date: now.addingTimeInterval(-60), text: "b", appName: nil),
            .init(date: now.addingTimeInterval(-86_400), text: "c", appName: nil),
        ]).entries
        #expect(HistoryExport.days(of: entries, calendar: calendar).map { $0.entries.map(\.text) } == [["a", "b"], ["c"]])
    }

    @Test func fileNameCarriesTheDate() {
        #expect(HistoryExport.fileName(prefix: "Murmeli history", date: now, calendar: calendar)
                == "Murmeli history 2026-12-10.md")
    }

    @Test func thousandsOfEntriesAreAllWritten() {
        let entries = (0..<5_000).map {
            DictationHistory.Entry(date: now.addingTimeInterval(-Double($0) * 600),
                                   text: "Diktat Nummer \($0) mit etwas Text, damit es nach einem Satz aussieht.",
                                   appName: $0.isMultiple(of: 3) ? nil : "Mail")
        }
        let text = export(entries, locale: german)
        #expect(text.components(separatedBy: "\n> ").count == 5_001)
    }
}
