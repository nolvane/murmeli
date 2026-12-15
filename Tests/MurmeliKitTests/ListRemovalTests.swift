import Testing
@testable import MurmeliKit

@Suite("List removal", .timeLimit(.minutes(1)))
struct ListRemovalTests {
    @Test("An entry comes back to its place, once")
    func restores() throws {
        var list = ["de", "en", "fr"]
        let removal = try #require(ListRemoval(from: &list) { $0 == "en" })
        #expect(list == ["de", "fr"])
        #expect(removal.restore(into: &list) { $0 == "en" })
        #expect(list == ["de", "en", "fr"])
        #expect(!removal.restore(into: &list) { $0 == "en" })
        #expect(list == ["de", "en", "fr"])
    }

    @Test("What changed meanwhile stays")
    func keepsChanges() throws {
        var list = ["de", "en", "fr"]
        let removal = try #require(ListRemoval(from: &list) { $0 == "fr" })
        list = ["it"]
        #expect(removal.restore(into: &list) { $0 == "fr" })
        #expect(list == ["it", "fr"])
    }

    @Test("Nothing to remove")
    func missing() {
        var list = ["de"]
        #expect(ListRemoval(from: &list) { $0 == "en" } == nil)
        #expect(list == ["de"])
    }
}
