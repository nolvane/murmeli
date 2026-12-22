import Foundation
import Testing
@testable import MurmeliKit

@Suite("Dictation history", .timeLimit(.minutes(1)))
struct DictationHistoryTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func hours(_ value: Double) -> Date {
        start.addingTimeInterval(value * 3600)
    }

    @Test("Keeps dictations newest first with the app they went to")
    func newestFirst() {
        var history = DictationHistory()
        history.add("Erster Text", appName: "Mail", at: hours(0), retention: .week)
        history.add("Zweiter Text", appName: nil, at: hours(1), retention: .week)
        #expect(history.entries.map(\.text) == ["Zweiter Text", "Erster Text"])
        #expect(history.entries.last?.appName == "Mail")
    }

    @Test("Stores nothing when the history is off, and ignores empty text")
    func offAndEmpty() {
        var history = DictationHistory()
        history.add("Hallo", at: hours(0), retention: .off)
        history.add("  \n", at: hours(0), retention: .week)
        #expect(history.entries.isEmpty)
    }

    @Test("Turning the history off removes everything")
    func turningOff() {
        var history = DictationHistory()
        history.add("Hallo", at: hours(0), retention: .forever)
        let removed = history.prune(retention: .off, now: hours(0))
        #expect(removed)
        #expect(history.entries.isEmpty)
    }

    @Test("A removed dictation comes back in its old place, with its time and app, and only once")
    func restore() throws {
        var history = DictationHistory()
        for (index, text) in ["eins", "zwei", "drei"].enumerated() {
            history.add(text, appName: "Mail", appBundleID: "com.apple.mail", verbatim: index == 1, at: hours(Double(index)),
                        retention: .week)
        }
        let before = history
        let entry = try #require(history.entries.first { $0.text == "zwei" })
        history.remove(id: entry.id)
        #expect(history.entries.map(\.text) == ["drei", "eins"])
        let restored = history.restore(entry, retention: .week, now: hours(3))
        #expect(restored)
        #expect(history == before)
        let again = history.restore(entry, retention: .week, now: hours(3))
        #expect(!again)
        #expect(history == before)
    }

    @Test("A removed dictation whose time is up, or with the history off, does not come back")
    func restoreTooOld() throws {
        var history = DictationHistory()
        history.add("alt", at: hours(0), retention: .forever)
        history.add("neu", at: hours(30), retention: .forever)
        let old = try #require(history.entries.last)
        history.remove(id: old.id)
        let tooOld = history.restore(old, retention: .day, now: hours(30))
        #expect(!tooOld)
        #expect(history.entries.map(\.text) == ["neu"])
        let historyOff = history.restore(old, retention: .off, now: hours(30))
        #expect(!historyOff)
        #expect(history.entries.map(\.text) == ["neu"])
        let kept = history.restore(old, retention: .forever, now: hours(30))
        #expect(kept)
        #expect(history.entries.map(\.text) == ["neu", "alt"])
    }

    @Test("Drops dictations once they are older than the chosen time")
    func retention() {
        var history = DictationHistory()
        history.add("vor acht Tagen", at: hours(0), retention: .forever)
        history.add("vor zwei Tagen", at: hours(6 * 24), retention: .forever)
        history.add("gerade eben", at: hours(8 * 24), retention: .forever)

        var week = history
        let weekRemoved = week.prune(retention: .week, now: hours(8 * 24))
        #expect(weekRemoved)
        #expect(week.entries.map(\.text) == ["gerade eben", "vor zwei Tagen"])

        var day = history
        day.prune(retention: .day, now: hours(8 * 24))
        #expect(day.entries.map(\.text) == ["gerade eben"])

        var forever = history
        let foreverRemoved = forever.prune(retention: .forever, now: hours(1000 * 24))
        #expect(!foreverRemoved)
        #expect(forever.entries.count == 3)
    }

    @Test("Adding a dictation also drops the old ones")
    func addPrunes() {
        var history = DictationHistory()
        history.add("alt", at: hours(0), retention: .day)
        history.add("neu", at: hours(25), retention: .day)
        #expect(history.entries.map(\.text) == ["neu"])
    }

    @Test("Search ignores case and accents and also matches the app")
    func search() {
        var history = DictationHistory()
        history.add("Treffen in Zürich um drei", appName: "Mail", at: hours(0), retention: .week)
        history.add("Einkaufsliste: Brot, Käse", appName: "Notizen", at: hours(1), retention: .week)
        #expect(history.matching("zurich").map(\.text) == ["Treffen in Zürich um drei"])
        #expect(history.matching("KÄSE").count == 1)
        #expect(history.matching("notizen").count == 1)
        #expect(history.matching("  ").count == 2)
        #expect(history.matching("Bern").isEmpty)
    }

    @Test("Single entries and everything can be deleted")
    func delete() throws {
        var history = DictationHistory()
        history.add("eins", at: hours(0), retention: .week)
        history.add("zwei", at: hours(1), retention: .week)
        let first = try #require(history.entries.first)
        history.remove(id: first.id)
        #expect(history.entries.map(\.text) == ["eins"])
        history.removeAll()
        #expect(history.entries.isEmpty)
    }

    @Test("The menu preview is one line, shortened at a word")
    func preview() {
        let entry = DictationHistory.Entry(
            date: start, text: "Guten Morgen,\nich komme heute etwas später ins Büro.", appName: nil)
        #expect(entry.preview(maxLength: 100) == "Guten Morgen, ich komme heute etwas später ins Büro.")
        #expect(entry.preview(maxLength: 30) == "Guten Morgen, ich komme heute…")
        let long = DictationHistory.Entry(date: start, text: String(repeating: "x", count: 40), appName: nil)
        #expect(long.preview(maxLength: 10) == "xxxxxxxxxx…")
    }

    @Test("Survives a round trip through JSON and stays sorted")
    func codable() throws {
        let history = DictationHistory(entries: [
            .init(date: hours(0), text: "alt", appName: nil),
            .init(date: hours(2), text: "neu", appName: "Slack"),
        ])
        #expect(history.entries.map(\.text) == ["neu", "alt"])
        let decoded = try JSONDecoder().decode(DictationHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded == history)
    }

    @Test("Keeps the app's bundle identifier for its icon (#162), in a round trip")
    func bundleID() throws {
        var history = DictationHistory()
        history.add("Hallo", appName: "Mail", appBundleID: "com.apple.mail", at: hours(0), retention: .week)
        #expect(history.entries.first?.appBundleID == "com.apple.mail")
        let decoded = try JSONDecoder().decode(DictationHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded.entries.first?.appBundleID == "com.apple.mail")
    }

    @Test("A history file from before #162 opens with every entry and no bundle identifier")
    func olderFile() throws {
        let json = """
        {"entries":[{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","date":10,"text":"Neu","appName":null,"verbatim":true},
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":0,"text":"Alt","appName":"Notes"}]}
        """
        let history = try JSONDecoder().decode(DictationHistory.self, from: Data(json.utf8))
        #expect(history.entries.map(\.text) == ["Neu", "Alt"])
        #expect(history.entries.map(\.appName) == [nil, "Notes"])
        #expect(history.entries.allSatisfy { $0.appBundleID == nil })
    }

    @Test("Search and export leave the bundle identifier out (#162)")
    func bundleIDNotSearchedOrExported() {
        var history = DictationHistory()
        history.add("Hallo", appName: "Mail", appBundleID: "com.apple.mail", at: hours(0), retention: .week)
        #expect(history.matching("com.apple").isEmpty)
        #expect(history.matching("Mail").count == 1)
        let withID = HistoryExport.markdown(history.entries, title: "History", locale: Locale(identifier: "en"))
        var plain = DictationHistory()
        plain.add("Hallo", appName: "Mail", at: hours(0), retention: .week)
        let without = HistoryExport.markdown(plain.entries, title: "History", locale: Locale(identifier: "en"))
        #expect(withID == without)
        #expect(!withID.contains("com.apple"))
    }

    // MARK: - A shorter time (#290, D-152)

    @Test("Counts what a new time would delete, and exactly that goes", arguments: [
        (HistoryRetention.week, HistoryRetention.day, 2), (.week, .off, 3), (.week, .week, 0), (.week, .month, 0), (.week, .forever, 0),
        (.forever, .week, 1), (.forever, .off, 4),
    ])
    func countLost(old: HistoryRetention, new: HistoryRetention, lost: Int) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The last one's time is already up with a week: it goes without a question.
        var history = DictationHistory(entries: [1, 30, 100, 400].map {
            .init(date: now.addingTimeInterval(-Double($0) * 3_600), text: "Words", appName: nil)
        })
        #expect(history.countLost(from: old, to: new, now: now) == lost)
        history.prune(retention: old, now: now)
        let before = history.entries.count
        history.prune(retention: new, now: now)
        #expect(before - history.entries.count == lost)
    }

    @Test("An empty history has nothing to ask about")
    func countLostEmpty() { #expect(DictationHistory().countLost(from: .week, to: .off) == 0) }
}
