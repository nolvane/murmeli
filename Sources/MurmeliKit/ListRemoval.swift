/// One entry taken out of a list, and its way back (#216, D-114): only this entry returns, to its place among what is there now, so a
/// change that came meanwhile (from another Mac, D-80) stays.
public struct ListRemoval<Element>: Sendable where Element: Sendable {
    public let element: Element
    public let index: Int

    /// Removes the first entry that matches; nil when none does.
    public init?(from list: inout [Element], where matches: (Element) -> Bool) {
        guard let index = list.firstIndex(where: matches) else { return nil }
        self.index = index
        element = list.remove(at: index)
    }

    /// Puts the entry back; false when one that matches is there again.
    @discardableResult
    public func restore(into list: inout [Element], unless isThere: (Element) -> Bool) -> Bool {
        guard !list.contains(where: isThere) else { return false }
        list.insert(element, at: min(index, list.count))
        return true
    }
}
