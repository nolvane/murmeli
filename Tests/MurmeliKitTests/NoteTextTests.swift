import Foundation
import Testing
@testable import MurmeliKit

/// A note's title, preview and file name from its text (#199): the first line is the title, in the list and in Finder.
struct NoteTextTests {
    @Test("The title is the first line without Markdown signs; an empty first line is \"Note\"")
    func titleIsTheFirstLine() {
        #expect(VoiceNote.title(ofText: "Call the garage\nabout the tires") == "Call the garage")
        #expect(VoiceNote.title(ofText: "## **Shopping** list\n- bread") == "Shopping list")
        #expect(VoiceNote.title(ofText: "- [ ] Buy [milk](https://example.com)") == "[ ] Buy milk")
        #expect(VoiceNote.title(ofText: "> A quote, with a comma") == "A quote, with a comma")
        #expect(VoiceNote.title(ofText: "") == "Note")
        #expect(VoiceNote.title(ofText: "   \nSecond line") == "Note")
        #expect(VoiceNote.title(ofText: "#\n") == "Note")
    }

    @Test("The preview is the text after the first line, plain, on one line and cut")
    func previewIsTheStartOfTheRest() {
        #expect(VoiceNote.preview(ofText: "Title\n\nFirst **bold** line\n- item two") == "First bold line item two")
        #expect(VoiceNote.preview(ofText: "Only a title") == "")
        let long = "T\n" + String(repeating: "word ", count: 100)
        let preview = VoiceNote.preview(ofText: long)
        #expect(preview.count <= 140)
        #expect(!preview.hasSuffix(" "))
    }

    @Test("A file keeps its date and time and takes the first line as its name; a taken name gets a number")
    func fileNameFollowsTheTitle() {
        let name = "2026-12-07 14.32 Call the garage.md"
        #expect(VoiceNote.titleMatches(fileName: name, text: "Call the garage\nmore"))
        #expect(VoiceNote.titleMatches(fileName: "2026-12-07 14.32 Call the garage 2.md", text: "Call the garage"))
        #expect(!VoiceNote.titleMatches(fileName: name, text: "Call the dentist"))
        #expect(VoiceNote.fileName(keepingDateOf: name, title: "Call the dentist", number: 1)
                == "2026-12-07 14.32 Call the dentist.md")
        #expect(VoiceNote.fileName(keepingDateOf: name, title: "Call: the dentist?", number: 3)
                == "2026-12-07 14.32 Call the dentist 3.md")
        #expect(VoiceNote.fileName(keepingDateOf: name, title: "", number: 1) == "2026-12-07 14.32 Note.md")
        #expect(VoiceNote.fileName(keepingDateOf: "Notes.txt", title: "x", number: 1) == nil)
        // A long first line is cut in the file name the way a voice note's title is.
        let long = String(repeating: "word ", count: 30)
        #expect(VoiceNote.titleMatches(fileName: VoiceNote.fileName(keepingDateOf: name, title: long, number: 1)!, text: long))
    }

    @Test("A voice note starts with its title as the first line, so list and Finder agree")
    func voiceNotesStartWithTheirTitle() {
        #expect(VoiceNote.withTitleLine("Garage", text: "Call them tomorrow.") == "Garage\n\nCall them tomorrow.")
        #expect(VoiceNote.withTitleLine("Call them tomorrow", text: "Call them tomorrow") == "Call them tomorrow")
        #expect(VoiceNote.withTitleLine("", text: "Text") == "Text")
    }

    @Test func dictationIsFittedLikeAPaste() {
        // The engine's real output: a capital and a period.
        #expect(VoiceNote.insertion(" Buy milk. ", before: "", after: "") == "Buy milk.")
        #expect(VoiceNote.insertion("about the tires.", before: "Call Anna", after: ".") == " about the tires")
        // A capital is never lowered, as in a paste.
        #expect(VoiceNote.insertion("Ask about it.", before: "Call Anna.", after: "") == " Ask about it.")
        #expect(VoiceNote.insertion("buy milk.", before: "Done. ", after: "") == "Buy milk.")
        #expect(VoiceNote.insertion("Buy milk.", before: "Shopping\n", after: "\nEggs") == "Buy milk.")
        #expect(VoiceNote.insertion("   ", before: "a", after: "b") == "")
    }

    @Test func dictationAppendedOnItsOwnLine() {
        #expect(VoiceNote.appending("eggs", to: "Shopping\n\n- milk\n") == "Shopping\n\n- milk\neggs\n")
        #expect(VoiceNote.appending("eggs", to: "") == "eggs\n")
        #expect(VoiceNote.appending(" ", to: "Shopping\n") == "Shopping\n")
    }
}
