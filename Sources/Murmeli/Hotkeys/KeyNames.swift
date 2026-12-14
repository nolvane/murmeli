import Carbon
import Foundation
import MurmeliKit

/// Labels for key codes in the current keyboard layout (so a Swiss "Z" shows as Z, not Y).
enum KeyNames {
    private static let special: [UInt16: String] = [
        UInt16(kVK_Return): "↩",
        UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Delete): "⌫",
        UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Escape): "⎋",
        UInt16(kVK_LeftArrow): "←",
        UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑",
        UInt16(kVK_DownArrow): "↓",
        UInt16(kVK_Home): "↖",
        UInt16(kVK_End): "↘",
        UInt16(kVK_PageUp): "⇞",
        UInt16(kVK_PageDown): "⇟",
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3", UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6", UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9", UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
        UInt16(kVK_F13): "F13", UInt16(kVK_F14): "F14", UInt16(kVK_F15): "F15", UInt16(kVK_F16): "F16",
        UInt16(kVK_F17): "F17", UInt16(kVK_F18): "F18", UInt16(kVK_F19): "F19", UInt16(kVK_F20): "F20",
    ]

    static let functionKeys: Set<UInt16> = Set(special.filter { $0.value.hasPrefix("F") }.keys)

    static func name(for keyCode: UInt16) -> String {
        if keyCode == UInt16(kVK_Space) { return String(localized: "Space", comment: "The space bar in a shortcut") }
        if let name = special[keyCode] { return name }
        if let character = character(for: keyCode), !character.isEmpty {
            return character.uppercased()
        }
        return String(localized: "Key \(Int(keyCode))")
    }

    static func display(_ shortcut: Shortcut?) -> String {
        guard let shortcut else { return String(localized: "Off", comment: "A shortcut that is turned off") }
        if let key = shortcut.modifierKey { return name(for: key) }
        return shortcut.displayString(keyName: name(for:))
    }

    /// One text per key for the caps of a shortcut field (#213): "⌥", "⇧", "Space"; a key on its own is one cap.
    static func caps(_ shortcut: Shortcut) -> [String] {
        if let key = shortcut.modifierKey { return [name(for: key)] }
        return shortcut.modifiers.caps + [name(for: shortcut.keyCode)]
    }

    /// "Right ⌥" in the user's language.
    static func name(for key: ModifierKey) -> String {
        let symbol = key.flag.symbols
        switch key {
        case .function: return "fn"
        case .rightCommand, .rightShift, .rightOption, .rightControl:
            return String(localized: "Right \(symbol)", comment: "A modifier key on the right side, such as Right ⌥")
        case .leftCommand, .leftShift, .leftOption, .leftControl:
            return String(localized: "Left \(symbol)", comment: "A modifier key on the left side, such as Left ⌥")
        }
    }

    /// The character a key types without modifiers in the current layout.
    static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
                ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data

        return layoutData.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length)
        }
    }

    /// The key code that types `character` in the current layout (e.g. "v" for ⌘V on any layout).
    static func keyCode(for character: String, fallback: UInt16) -> UInt16 {
        for code in UInt16(0)..<UInt16(128) where self.character(for: code)?.lowercased() == character {
            return code
        }
        return fallback
    }
}
