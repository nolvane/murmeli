import Foundation

/// The text "Paste last dictation" and "Copy last dictation" use, and when Murmeli forgets it (#76).
public enum LastDictation {

    /// The dictation still in memory, else the newest history entry (after a restart), else none.
    public static func text(memory: String?, history: DictationHistory) -> String? {
        memory ?? history.entries.first?.text
    }

    /// Whether removing history entries also forgets the dictation in memory: clearing the history
    /// (`removed` is nil) always does, deleting one entry only when it is the one kept in memory. Matched by
    /// entry, not by text, so deleting an older entry with the same words keeps it.
    public static func forgets(memoryEntry: DictationHistory.Entry.ID?, removed: Set<DictationHistory.Entry.ID>?) -> Bool {
        guard let removed else { return true }
        guard let memoryEntry else { return false }
        return removed.contains(memoryEntry)
    }
}
