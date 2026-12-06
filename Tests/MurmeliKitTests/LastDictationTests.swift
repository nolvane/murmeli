import Foundation
import Testing
@testable import MurmeliKit

/// "Paste last dictation" and "Copy last dictation" (#76).
struct LastDictationTests {

    private func history(_ texts: [String]) -> DictationHistory {
        DictationHistory(entries: texts.enumerated().map {
            .init(date: Date(timeIntervalSince1970: 1_000 - Double($0.offset)), text: $0.element, appName: nil)
        })
    }

    @Test("The dictation in memory first, then the newest history entry, then none")
    func source() {
        #expect(LastDictation.text(memory: "Rewritten text", history: history(["Older"])) == "Rewritten text")
        #expect(LastDictation.text(memory: nil, history: history(["Newest", "Older"])) == "Newest")
        #expect(LastDictation.text(memory: nil, history: DictationHistory()) == nil)
    }

    @Test("Clearing the history forgets it; deleting forgets it only for its own entry")
    func forgetting() {
        let kept = UUID(), other = UUID()
        #expect(LastDictation.forgets(memoryEntry: kept, removed: nil))
        #expect(LastDictation.forgets(memoryEntry: nil, removed: nil))
        #expect(LastDictation.forgets(memoryEntry: kept, removed: [kept]))
        #expect(!LastDictation.forgets(memoryEntry: kept, removed: [other]))
        // With the history off nothing is in it, so deleting an entry can't be the one in memory.
        #expect(!LastDictation.forgets(memoryEntry: nil, removed: [other]))
    }

    @Test("Adding returns the new entry's ID, none when the history is off or the text empty")
    func addReturnsID() {
        var history = DictationHistory()
        let id = history.add("Hallo", at: Date(), retention: .week)
        #expect(id != nil && history.entries.first?.id == id)
        #expect(history.add("Hallo", at: Date(), retention: .off) == nil)
        #expect(history.add("   ", at: Date(), retention: .week) == nil)
    }

    @Test("The paste shortcut's default is ⌥⇧V, apart from the other two")
    func defaultShortcut() throws {
        let shortcut = Shortcut.defaultPasteLast
        #expect(shortcut.kind == .keyCombo && shortcut.keyCode == 9 && shortcut.modifiers == [.option, .shift])
        #expect(shortcut != .defaultToggle && shortcut != .defaultPushToTalk)
        let decoded = try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(shortcut))
        #expect(decoded == shortcut)
    }
}
