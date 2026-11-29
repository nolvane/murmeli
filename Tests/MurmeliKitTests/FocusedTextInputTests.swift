import Testing
@testable import MurmeliKit

struct FocusedTextInputTests {
    @Test func textFieldsTakeText() {
        #expect(FocusedTextInput.acceptsText(role: "AXTextField", selectionSettable: false))
        #expect(FocusedTextInput.acceptsText(role: "AXTextArea", selectionSettable: true))
        #expect(FocusedTextInput.acceptsText(role: "AXComboBox", selectionSettable: false))
    }

    @Test func editableWebContentTakesText() {
        // A contenteditable element in a web page: a group whose insertion point can be moved.
        #expect(FocusedTextInput.acceptsText(role: "AXGroup", selectionSettable: true))
    }

    @Test func otherElementsDoNot() {
        #expect(!FocusedTextInput.acceptsText(role: "AXButton", selectionSettable: false))
        #expect(!FocusedTextInput.acceptsText(role: "AXList", selectionSettable: false))
        #expect(!FocusedTextInput.acceptsText(role: "AXStaticText", selectionSettable: false))
        #expect(!FocusedTextInput.acceptsText(role: "AXWebArea", selectionSettable: false))
    }

    @Test func nothingFocusedDoesNot() {
        #expect(!FocusedTextInput.acceptsText(role: nil, selectionSettable: false))
        #expect(!FocusedTextInput.acceptsText(role: nil, selectionSettable: true))
    }
}
