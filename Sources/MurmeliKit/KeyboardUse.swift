import Foundation

/// Whether the keyboard or the pointer was used last (#213, D-108): a control with the keyboard shows its focus ring only
/// after the keys that move between and inside controls, never after a click.
public enum KeyboardUse {
    /// Tab, the arrow keys, Home, End, Page Up and Page Down, by key code.
    static let movingKeys: Set<UInt16> = [48, 123, 124, 125, 126, 115, 119, 116, 121]

    /// The state after a key was pressed: typing and shortcuts with ⌘ leave it as it was.
    public static func afterKey(_ keyCode: UInt16, command: Bool, before: Bool) -> Bool {
        !command && movingKeys.contains(keyCode) ? true : before
    }
}
