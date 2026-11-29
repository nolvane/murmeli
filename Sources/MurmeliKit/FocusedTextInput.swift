/// Whether the element with the keyboard focus, as Accessibility describes it, takes typed text.
///
/// Murmeli only puts the previous clipboard back when it does. Without a text field the paste goes
/// nowhere, so the dictation stays on the clipboard to paste with ⌘V. Some apps (Chrome, Electron
/// apps) do not always describe their fields; there the paste still works, the dictation just stays
/// on the clipboard too.
public enum FocusedTextInput {
    /// Accessibility roles of elements that take text.
    public static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]

    /// - Parameters:
    ///   - role: the focused element's role; nil when nothing has the focus or the app does not say.
    ///   - selectionSettable: whether the element lets the insertion point be moved
    ///     (`AXSelectedTextRange` is settable), as editable web content does.
    public static func acceptsText(role: String?, selectionSettable: Bool) -> Bool {
        guard let role else { return false }
        return textRoles.contains(role) || selectionSettable
    }
}
