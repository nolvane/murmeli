import CoreGraphics
import Foundation

/// Murmeli's own menu (#228, D-128), what it shows and how it moves, without AppKit: built from groups of items as the rows'
/// menus have them, laid out in fixed heights, moved through with the keyboard, and placed so it stays whole on its screen.
public enum MenuModel {
    /// One line of the menu.
    public enum Entry: Equatable, Sendable {
        case item(Item)
        case divider
        case title(String)

        public var item: Item? {
            if case .item(let item) = self { return item }
            return nil
        }
    }

    /// An item: its title, the key shown at its right, and whether it can act now.
    public struct Item: Equatable, Sendable {
        public let title: String
        public var key: String?
        public var isOff: Bool
        public var isDestructive: Bool
        /// A checkmark before the title: on or off; nil shows none.
        public var isChecked: Bool?

        public init(title: String, key: String? = nil, isOff: Bool = false, isDestructive: Bool = false, isChecked: Bool? = nil) {
            self.title = title
            self.key = key
            self.isOff = isOff
            self.isDestructive = isDestructive
            self.isChecked = isChecked
        }
    }

    /// The groups' lines with a divider between two groups, empty groups left out, so a divider never stands at an edge or next
    /// to another one.
    public static func entries(_ groups: [[Entry]]) -> [Entry] {
        var result: [Entry] = []
        for group in groups where !group.isEmpty {
            if !result.isEmpty { result.append(.divider) }
            result.append(contentsOf: group)
        }
        return result
    }

    // MARK: - Layout

    public static let inset: CGFloat = 6
    public static let itemHeight: CGFloat = 30
    public static let dividerHeight: CGFloat = 9
    public static let titleHeight: CGFloat = 24
    public static let minimumWidth: CGFloat = 160

    public static func height(of entry: Entry) -> CGFloat {
        switch entry {
        case .item: return itemHeight
        case .divider: return dividerHeight
        case .title: return titleHeight
        }
    }

    /// Each line's top, measured from the menu's top (its inset included), and the menu's whole height.
    public static func tops(_ entries: [Entry]) -> (tops: [CGFloat], height: CGFloat) {
        var y = inset
        var tops: [CGFloat] = []
        for entry in entries {
            tops.append(y)
            y += height(of: entry)
        }
        return (tops, y + inset)
    }

    /// The line at a height from the menu's top; nil on the inset.
    public static func index(at y: CGFloat, in entries: [Entry]) -> Int? {
        let (tops, _) = tops(entries)
        for (index, top) in tops.enumerated() where y >= top && y < top + height(of: entries[index]) { return index }
        return nil
    }

    /// Whether a line can be chosen: an item that is not off.
    public static func isChoosable(_ entries: [Entry], _ index: Int) -> Bool {
        entries.indices.contains(index) && entries[index].item.map { !$0.isOff } == true
    }

    // MARK: - Keyboard

    /// The next choosable line after `index` (before, with `forward` false), or the first (last) one from nothing; it stops at
    /// the ends, as macOS's menus do.
    public static func move(from index: Int?, forward: Bool, in entries: [Entry]) -> Int? {
        let order = forward ? Array(entries.indices) : Array(entries.indices.reversed())
        let start: Int
        if let index, let position = order.firstIndex(of: index) { start = position + 1 } else { start = 0 }
        guard start < order.count else { return index }
        return order[start...].first { isChoosable(entries, $0) } ?? index
    }

    /// The first (Home) or last (End) choosable line.
    public static func end(first: Bool, in entries: [Entry]) -> Int? {
        first ? entries.indices.first { isChoosable(entries, $0) } : entries.indices.last { isChoosable(entries, $0) }
    }

    /// The first choosable line whose title starts with what was typed, case and accents ignored, from the current one on.
    public static func match(_ typed: String, from index: Int?, in entries: [Entry]) -> Int? {
        let typed = typed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !typed.isEmpty else { return index }
        let start = index ?? 0
        let order = Array(entries.indices[start...]) + Array(entries.indices[..<start])
        return order.first { position in
            guard isChoosable(entries, position), let title = entries[position].item?.title else { return false }
            return title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).hasPrefix(typed)
        } ?? index
    }

    // MARK: - Placement

    /// Where a menu of `size` opens for an anchor (a … button, or the pointer as a rectangle of no size), in a y-up screen frame:
    /// under the anchor, its right edge on the anchor's with `alignRight` (a … button) or its left edge on the anchor's;
    /// above when there is more room there; moved sideways to stay inside `visible`, and no taller than it (then it scrolls).
    public static func place(size: CGSize, anchor: CGRect, alignRight: Bool, gap: CGFloat = 4,
                             visible: CGRect) -> (frame: CGRect, scrolls: Bool) {
        let below = anchor.minY - gap - visible.minY
        let above = visible.maxY - anchor.maxY - gap
        let height: CGFloat
        let y: CGFloat
        if size.height <= below {
            height = size.height
            y = anchor.minY - gap - height
        } else if size.height <= above {
            height = size.height
            y = anchor.maxY + gap
        } else {
            // Taller than either side: as tall as the screen allows, from the edge with more room, and it scrolls.
            height = min(size.height, visible.height)
            y = below >= above ? visible.minY : visible.maxY - height
        }
        var x = alignRight ? anchor.maxX - size.width : anchor.minX
        x = min(max(x, visible.minX), visible.maxX - size.width)
        // An anchor outside the visible area (a pop-up scrolled out of view that VoiceOver presses, #249) still gets its menu whole
        // on the screen.
        let inside = min(max(y, visible.minY), visible.maxY - height)
        return (CGRect(x: x, y: inside, width: size.width, height: height), height < size.height)
    }
}
