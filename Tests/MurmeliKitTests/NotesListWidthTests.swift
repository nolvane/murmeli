import CoreGraphics
import Testing
@testable import MurmeliKit

@Suite("Notes list width (#229, D-120)")
struct NotesListWidthTests {
    @Test("A wide page shows the stored width within 200 and 480 pt")
    func limits() {
        #expect(NotesListWidth.shown(stored: 260, page: 1_400) == 260)
        #expect(NotesListWidth.shown(stored: 600, page: 1_400) == 480)
        #expect(NotesListWidth.shown(stored: 120, page: 1_400) == 200)
    }

    @Test("The note keeps 320 pt: in the smallest page the list is 200 to 275 pt, and the stored width comes back later")
    func narrowPage() {
        // The main window's smallest page is 596 pt.
        #expect(NotesListWidth.shown(stored: 480, page: 596) == 275)
        #expect(NotesListWidth.shown(stored: 120, page: 596) == 200)
        #expect(NotesListWidth.shown(stored: 480, page: 1_000) == 480)
    }

    @Test("A page too small for both keeps the list at its narrowest")
    func tooSmall() {
        #expect(NotesListWidth.shown(stored: 260, page: 400) == 200)
    }

    @Test("A list whose header needs more than 200 pt never gets narrower than that, also in the smallest page (#240)")
    func header() {
        #expect(NotesListWidth.shown(stored: 120, page: 1_400, narrowest: 273) == 273)
        #expect(NotesListWidth.shown(stored: 260, page: 1_400, narrowest: 273) == 273)
        #expect(NotesListWidth.shown(stored: 300, page: 1_400, narrowest: 273) == 300)
        #expect(NotesListWidth.shown(stored: 480, page: 596, narrowest: 273) == 275)
        #expect(NotesListWidth.shown(stored: 260, page: 400, narrowest: 273) == 273)
        #expect(NotesListWidth.shown(stored: 120, page: 1_400, narrowest: 150) == 200)
    }

    @Test("#276: at the main window's default size the default list shows as it is, and the note keeps more than before")
    func defaultSize() {
        let page: CGFloat = 1_200 - 216 - 1
        #expect(NotesListWidth.shown(stored: NotesListWidth.standard, page: page) == NotesListWidth.standard)
        #expect(page - NotesListWidth.standard - NotesListWidth.separator > 860 - 216 - 1 - 260 - 1)
        // Wide enough for a meeting's title in the widest of the five languages (62 pt of row margins around 390 pt).
        #expect(NotesListWidth.standard >= 452)
    }
}
