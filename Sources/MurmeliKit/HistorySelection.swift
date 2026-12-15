/// Which dictation is chosen next in the history (#216, D-115), whose rows are no table of macOS's (D-67).
public enum HistorySelection {
    /// The entry `offset` rows from the chosen one, at most the first or last; the first (or, going up, the last) when none is
    /// chosen or the chosen one isn't shown. Nil without entries.
    public static func next<ID: Equatable>(after chosen: ID?, by offset: Int, in ids: [ID]) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let chosen, let index = ids.firstIndex(of: chosen) else { return offset < 0 ? ids.last : ids.first }
        return ids[min(max(index + offset, 0), ids.count - 1)]
    }

    /// What is chosen once an entry is gone: the one after it, else the one before, else none.
    public static func afterRemoving<ID: Equatable>(_ removed: ID, from ids: [ID]) -> ID? {
        guard let index = ids.firstIndex(of: removed) else { return nil }
        if ids.indices.contains(index + 1) { return ids[index + 1] }
        return index > 0 ? ids[index - 1] : nil
    }
}
