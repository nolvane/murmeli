import Testing
@testable import MurmeliKit

@Suite("History selection", .timeLimit(.minutes(1)))
struct HistorySelectionTests {
    private let ids = ["a", "b", "c"]

    @Test("The arrow keys move one row and stop at the ends")
    func steps() {
        #expect(HistorySelection.next(after: "a", by: 1, in: ids) == "b")
        #expect(HistorySelection.next(after: "c", by: 1, in: ids) == "c")
        #expect(HistorySelection.next(after: "a", by: -1, in: ids) == "a")
        #expect(HistorySelection.next(after: nil, by: 1, in: ids) == "a")
        #expect(HistorySelection.next(after: nil, by: -1, in: ids) == "c")
        #expect(HistorySelection.next(after: "gone", by: 1, in: ids) == "a")
        #expect(HistorySelection.next(after: "a", by: 1, in: [String]()) == nil)
    }

    @Test("After a delete the next one is chosen, at the end the one before")
    func removing() {
        #expect(HistorySelection.afterRemoving("b", from: ids) == "c")
        #expect(HistorySelection.afterRemoving("c", from: ids) == "b")
        #expect(HistorySelection.afterRemoving("a", from: ["a"]) == nil)
        #expect(HistorySelection.afterRemoving("x", from: ids) == nil)
    }
}
