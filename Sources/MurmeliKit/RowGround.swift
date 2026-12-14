import Foundation

/// The ground of a row you can choose (#214, D-109): a section in the sidebar, a settings page, a search result. Light when
/// chosen, stronger while the arrow keys choose it, never a border.
public enum RowGround {
    /// `keyboard`: the rows have the keyboard, and it was used last. `hover` is the ground under the pointer.
    public static func color(selected: Bool, hovered: Bool, keyboard: Bool, hover: DesignColor = .fillRow) -> DesignColor? {
        if selected { return keyboard ? .accentSoftStrong : .accentSoft }
        return hovered ? hover : nil
    }
}
