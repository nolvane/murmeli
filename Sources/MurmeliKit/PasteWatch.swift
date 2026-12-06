import Foundation

/// What Murmeli does once the app it pasted into read the dictation from the clipboard, or did not (D-38).
///
/// The dictation goes on the clipboard as a lazy item: macOS asks Murmeli for the text when an app reads it,
/// and that request is the sign the paste arrived. The old clipboard comes back only then, a short grace later,
/// never on a fixed timer. When nothing reads it in time, the dictation stays on the clipboard for ⌘V.
public enum PasteWatch {
    /// How long Murmeli waits for the app to take the text (the owner's decision on #75).
    public static let timeout: TimeInterval = 3
    /// Browsers read the clipboard in steps; the old contents come back only after this.
    public static let graceAfterRead: TimeInterval = 0.2

    public enum Event: Sendable {
        /// An app read the dictation.
        case read
        /// Nothing read it within `timeout`.
        case timeout
        /// A later paste, or Murmeli quitting, ended the wait first.
        case superseded
    }

    public enum Outcome: Equatable, Sendable {
        /// The app took the text into a text field.
        case pasted
        /// The text was read, but no text field seemed to have the focus: it stays on the clipboard.
        case pastedWithoutTextField
        /// Nothing took the text: it stays on the clipboard and the pill says so.
        case notPasted
    }

    public struct Result: Equatable, Sendable {
        /// What the pill says; `nil` says nothing.
        public var outcome: Outcome?
        /// Put the previous clipboard contents back (only when a snapshot was taken, and only if the clipboard
        /// is still Murmeli's then).
        public var restore: Bool
        /// Replace the lazy item with plain text, so ⌘V still works after Murmeli moved on or quit.
        public var keepAsPlainText: Bool

        public init(outcome: Outcome?, restore: Bool, keepAsPlainText: Bool) {
            self.outcome = outcome
            self.restore = restore
            self.keepAsPlainText = keepAsPlainText
        }
    }

    /// - Parameters:
    ///   - textFieldSeen: A text field had the focus when Murmeli pasted.
    ///   - hasSnapshot: The previous clipboard was saved to come back (restore on, text field seen).
    ///   - clipboardStillOurs: Nothing else was copied since Murmeli wrote the dictation.
    public static func resolve(_ event: Event, textFieldSeen: Bool, hasSnapshot: Bool,
                               clipboardStillOurs: Bool) -> Result {
        switch event {
        case .read:
            return Result(outcome: textFieldSeen ? .pasted : .pastedWithoutTextField,
                          restore: hasSnapshot, keepAsPlainText: false)
        case .timeout:
            // Something copied meanwhile stays, and then ⌘V would not paste the dictation: say nothing.
            guard clipboardStillOurs else { return Result(outcome: nil, restore: false, keepAsPlainText: false) }
            return Result(outcome: .notPasted, restore: false, keepAsPlainText: true)
        case .superseded:
            return Result(outcome: nil, restore: hasSnapshot, keepAsPlainText: !hasSnapshot && clipboardStillOurs)
        }
    }

    /// A late read or timeout speaks only for the latest paste, never over a dictation that started since.
    public static func showsOutcome(paste: Int, latest: Int) -> Bool {
        paste == latest
    }
}
