import Foundation
import MurmeliKit
import Testing

@Suite("A note shown formatted (#147, D-79)")
struct NoteMarkdownTests {
    private func text(_ block: NoteMarkdown.Block) -> String { block.runs.map(\.text).joined() }

    @Test("Headings, lists, quotes and code become blocks without their Markdown signs (AC4)")
    func blocks() {
        let blocks = NoteMarkdown.blocks("""
        # Plan
        Some **bold** and *italic* text with `code` and a [link](https://example.com).

        - first
        - second
          1. nested

        1. one
        2. two

        > quoted

        ```
        let x = 1
        ```
        """)
        #expect(blocks.map(\.kind) == [
            .heading(1), .paragraph, .listItem(marker: "•", depth: 0), .listItem(marker: "•", depth: 0),
            .listItem(marker: "1.", depth: 1), .listItem(marker: "1.", depth: 0), .listItem(marker: "2.", depth: 0),
            .quote, .code,
        ])
        #expect(text(blocks[0]) == "Plan")
        #expect(text(blocks[1]) == "Some bold and italic text with code and a link.")
        #expect(blocks[1].runs.first { $0.text == "bold" }?.bold == true)
        #expect(blocks[1].runs.first { $0.text == "italic" }?.italic == true)
        #expect(blocks[1].runs.first { $0.text == "code" }?.code == true)
        #expect(blocks[1].runs.first { $0.text == "link" }?.link == URL(string: "https://example.com"))
        #expect(text(blocks[8]) == "let x = 1")
        let all = blocks.map(text).joined()
        #expect(!all.contains("#") && !all.contains("**") && !all.contains("`") && !all.contains("]("))
    }

    @Test("A plain voice note keeps its line breaks and paragraphs (AC5)")
    func plain() {
        let blocks = NoteMarkdown.blocks("Call the garage.\nAsk about the tires.\n\nThen pay the bill.\n")
        #expect(blocks.map(\.kind) == [.paragraph, .paragraph])
        #expect(text(blocks[0]) == "Call the garage.\nAsk about the tires.")
        #expect(text(blocks[1]) == "Then pay the bill.")
    }

    @Test("Text that isn't Markdown at all, and an empty note, still show")
    func odd() {
        #expect(NoteMarkdown.blocks("").isEmpty)
        #expect(NoteMarkdown.blocks("2 * 3 = 6 and a_b_c").map(text) == ["2 * 3 = 6 and a_b_c"])
    }

    @Test("A new note's title is its first line without Markdown signs, cut like a voice note's (Q2 A)")
    func title() {
        #expect(VoiceNote.titleForNewNote("# Shopping list\n- milk") == "Shopping list")
        #expect(VoiceNote.titleForNewNote("\n\n  - **Call** the garage, then pay") == "Call the garage")
        #expect(VoiceNote.titleForNewNote("   \n") == VoiceNote.defaultTitle)
        #expect(VoiceNote.titleForNewNote(String(repeating: "word ", count: 40)).count <= 50)
    }

    @Test("The saved text ends with exactly one line break (AC8)")
    func content() {
        #expect(VoiceNote.content("Hello\n\n\n") == "Hello\n")
        #expect(VoiceNote.content("Hello") == "Hello\n")
    }

    @Test("A list item's second paragraph has no second marker")
    func listItemParagraphs() {
        let blocks = NoteMarkdown.blocks("- First\n\n  More about first\n- Second\n")
        #expect(blocks.map(\.kind) == [.listItem(marker: "•", depth: 0), .listItem(marker: "", depth: 0),
                                        .listItem(marker: "•", depth: 0)])
    }

    @Test("Plain text for the title has no Markdown signs")
    func plainText() {
        #expect(NoteMarkdown.plainText("# Plan\n\nSome **bold** text.\n- one\n") == "Plan\nSome bold text.\none")
    }
}
