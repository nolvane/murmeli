import Testing
@testable import MurmeliKit

struct ClipboardRestoreTests {
    @Test func restoresOrdinaryContents() {
        #expect(ClipboardRestore.shouldRestore(itemTypes: [["public.utf8-plain-text"]]))
        #expect(ClipboardRestore.shouldRestore(itemTypes: [["public.png"], ["public.utf8-plain-text", "public.html"]]))
    }

    @Test func restoresAnEmptyClipboard() {
        #expect(ClipboardRestore.shouldRestore(itemTypes: []))
    }

    @Test func leavesPasswordsAlone() {
        #expect(!ClipboardRestore.shouldRestore(
            itemTypes: [["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]]))
        #expect(!ClipboardRestore.shouldRestore(
            itemTypes: [["public.png"], ["org.nspasteboard.ConcealedType", "public.utf8-plain-text"]]))
    }
}
