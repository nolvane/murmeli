import CoreGraphics

/// The notes list beside a note (#229, D-120): 460 pt unless you drag its edge (#276, D-137: a meeting's title in any of
/// the five languages shows whole), between 200 and 480 pt, and never so wide
/// that the note gets less than 320 pt, unless the list's header needs more (#240, D-122). In a narrower window the list shrinks to fit; the width you dragged stays stored
/// and comes back when the window is wide again.
public enum NotesListWidth {
    public static let standard: CGFloat = 460
    public static let narrowest: CGFloat = 200
    public static let widest: CGFloat = 480
    /// The least the note keeps beside the list.
    public static let noteNarrowest: CGFloat = 320
    /// The line between list and note.
    public static let separator: CGFloat = 1
    /// What VoiceOver's increment and decrement change.
    public static let step: CGFloat = 20

    /// The list's width for the stored width in a page this wide (list, line and note together). `narrowest` is more
    /// than 200 pt where the list's header needs it, as the Meetings page in German (#240): the header stays whole.
    public static func shown(stored: CGFloat, page: CGFloat, narrowest: CGFloat = narrowest) -> CGFloat {
        let room = page - separator - noteNarrowest
        return max(Self.narrowest, narrowest, min(widest, stored, room)).rounded()
    }
}
